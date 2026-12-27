import Contacts
import Intents
import UserNotifications

/// Turns a message push into a communication notification: the sender's
/// photo on the left with the app icon as a badge (like WhatsApp).
///
/// Push fields come from functions/src/messages/messages.service.ts:
///   type=message, chatId, senderId, senderName, senderPhone, senderPhotoUrl,
///   isGroup, title (chat or group name), body.
/// The sender is shown by the name saved in the phone's contacts, otherwise by
/// their phone number; the account's own name is the last resort. Group
/// messages read: sender, group name, message.
final class NotificationService: UNNotificationServiceExtension {
  private var contentHandler: ((UNNotificationContent) -> Void)?
  private var fallback: UNMutableNotificationContent?
  /// The delivery receipt in flight; the notification waits for it briefly.
  private let ack = DispatchGroup()

  override func didReceive(
    _ request: UNNotificationRequest,
    withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void
  ) {
    self.contentHandler = contentHandler
    let content = (request.content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
    fallback = content
    let info = request.content.userInfo
    // The second tick: this phone has the message, even with ChitChat closed.
    Self.sendDeliveryReceipt(info, group: ack)
    // Messages, and reactions to my messages / voice notes / status: all
    // shown as coming from the person (their photo, app icon as a badge).
    let type = info["type"] as? String ?? ""
    guard ["message", "reaction", "status_reaction"].contains(type), info["senderId"] != nil else {
      return finish(content)
    }

    let senderId = info["senderId"] as? String ?? ""
    let phone = info["senderPhone"] as? String ?? ""
    let serverName = info["senderName"] as? String ?? ""
    let isGroup = type == "message" && (info["isGroup"] as? String) == "true"
    let chatId = info["chatId"] as? String ?? info["statusId"] as? String ?? request.identifier
    let name = Self.label(phone: phone, fallback: serverName.isEmpty ? content.title : serverName)
    // The server sends a group's name as the title.
    let groupName: String? = isGroup ? (content.title.isEmpty ? "Group" : content.title) : nil

    var body = content.body
    // Groups arrive as "<server name>: text". The sender has a line of their
    // own, so a group message reads: sender / group name / message.
    if isGroup, !serverName.isEmpty, body.hasPrefix("\(serverName): ") {
      body = String(body.dropFirst(serverName.count + 2))
    }
    content.body = body
    // Communication notifications draw the sender as the title and the group
    // as the subtitle; the same is set here for when that step fails.
    content.title = name
    if let groupName = groupName { content.subtitle = groupName }

    Self.loadImage(info["senderPhotoUrl"] as? String) { [weak self] image in
      guard let self = self else { return }
      let sender = INPerson(
        personHandle: INPersonHandle(value: phone.isEmpty ? senderId : phone, type: phone.isEmpty ? .unknown : .phoneNumber),
        nameComponents: nil,
        displayName: name,
        image: image,
        contactIdentifier: nil,
        customIdentifier: senderId
      )
      // A group needs more than one recipient and a group name to be drawn
      // as a group conversation.
      let me = INPerson(
        personHandle: INPersonHandle(value: "me", type: .unknown),
        nameComponents: nil, displayName: nil, image: nil,
        contactIdentifier: nil, customIdentifier: nil, isMe: true
      )
      let intent = INSendMessageIntent(
        recipients: isGroup ? [me, sender] : [me],
        outgoingMessageType: .outgoingMessageText,
        content: body,
        speakableGroupName: groupName.map { INSpeakableString(spokenPhrase: $0) },
        conversationIdentifier: chatId,
        serviceName: nil,
        sender: sender,
        attachments: nil
      )
      let interaction = INInteraction(intent: intent, response: nil)
      interaction.direction = .incoming
      interaction.donate { _ in
        do {
          let updated = try content.updating(from: intent)
          self.finish(updated)
        } catch {
          self.finish(content)
        }
      }
    }
  }

  override func serviceExtensionTimeWillExpire() {
    if let fallback = fallback { finish(fallback) }
  }

  private func finish(_ content: UNNotificationContent) {
    guard let handler = contentHandler else { return }
    contentHandler = nil
    // Let the receipt finish (up to 4 s) before the extension may be stopped.
    DispatchQueue.global().async { [ack] in
      _ = ack.wait(timeout: .now() + 4)
      handler(content)
    }
  }

  /// Tell the server this phone received the message (functions
  /// ackDelivery). The push carries a one-time code for this person and
  /// message, so the extension needs no sign-in.
  static func sendDeliveryReceipt(_ info: [AnyHashable: Any], group: DispatchGroup) {
    guard (info["type"] as? String) == "message",
          let chatId = info["chatId"] as? String,
          let messageId = info["messageId"] as? String,
          let uid = info["ackUid"] as? String,
          let code = info["ackCode"] as? String,
          let urlString = info["ackUrl"] as? String,
          let url = URL(string: urlString),
          url.scheme == "https" || url.host == "127.0.0.1" else { return }
    var req = URLRequest(url: url)
    req.httpMethod = "POST"
    req.timeoutInterval = 4
    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
    req.httpBody = try? JSONSerialization.data(withJSONObject: [
      "chatId": chatId, "messageId": messageId, "uid": uid, "code": code,
    ])
    group.enter()
    URLSession.shared.dataTask(with: req) { _, _, _ in group.leave() }.resume()
  }

  /// Saved contact name for [phone], else the number, else [fallback].
  /// Uses the app's contacts permission; nothing is read without it.
  ///
  /// CNContact.predicateForContacts(matching:) matches loosely (it can return
  /// a contact whose number only ends like this one), so every candidate is
  /// checked: one of its numbers must be the same number, written either in
  /// full (+27 82 123 4567) or nationally (082 123 4567).
  static func label(phone: String, fallback: String) -> String {
    guard !phone.isEmpty else { return fallback.isEmpty ? "New message" : fallback }
    let status = CNContactStore.authorizationStatus(for: .contacts)
    var allowed = status == .authorized
    if #available(iOS 18.0, *), status == .limited { allowed = true }
    if allowed, let name = savedName(for: phone) { return name }
    return phone
  }

  static func savedName(for phone: String) -> String? {
    let keys: [CNKeyDescriptor] = [
      CNContactFormatter.descriptorForRequiredKeys(for: .fullName),
      CNContactPhoneNumbersKey as CNKeyDescriptor,
    ]
    let predicate = CNContact.predicateForContacts(matching: CNPhoneNumber(stringValue: phone))
    guard let candidates = try? CNContactStore().unifiedContacts(matching: predicate, keysToFetch: keys) else { return nil }
    for contact in candidates where contact.phoneNumbers.contains(where: { sameNumber($0.value.stringValue, phone) }) {
      if let full = CNContactFormatter.string(from: contact, style: .fullName), !full.isEmpty { return full }
    }
    return nil
  }

  /// The same phone number: identical digits, or a national form ("0" +
  /// the number) of the international one. The national significant number
  /// (the last 9 digits for South Africa) must match exactly, never a shorter
  /// suffix.
  static func sameNumber(_ saved: String, _ e164: String) -> Bool {
    let a = saved.filter(\.isNumber)
    let b = e164.filter(\.isNumber)
    if a.isEmpty || b.isEmpty { return false }
    if a == b { return true }
    // "00" international prefix written instead of "+".
    if a.hasPrefix("00"), String(a.dropFirst(2)) == b { return true }
    // National form: leading 0 + the number without its country code.
    if a.hasPrefix("0"), a.count >= 9, b.hasSuffix(String(a.dropFirst())) {
      let country = b.dropLast(a.count - 1)
      return (1...3).contains(country.count)
    }
    return false
  }

  static func loadImage(_ url: String?, done: @escaping (INImage?) -> Void) {
    guard let s = url, !s.isEmpty, let u = URL(string: s) else { return done(nil) }
    var req = URLRequest(url: u)
    req.timeoutInterval = 8
    URLSession.shared.dataTask(with: req) { data, response, _ in
      let ok = (response as? HTTPURLResponse)?.statusCode == 200
      done(ok && data != nil && !data!.isEmpty ? INImage(imageData: data!) : nil)
    }.resume()
  }
}
