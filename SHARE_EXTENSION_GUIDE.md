# iOS Share Extension Setup Guide

This guide explains how to add ChitChat to the iOS system share sheet, so users can share photos, videos, and other content directly to ChitChat contacts — just like WhatsApp.

---

## What You'll Build

After following this guide, when users tap the Share button in Photos, Safari, or any other app:
- **ChitChat will appear** in the app suggestions (bottom row)
- **Frequent ChitChat contacts** will appear at the top (like WhatsApp does)
- Users can tap a contact to send the content directly via ChitChat

---

## Step 1: Create the Share Extension Target in Xcode

1. Open `chitchat/ios/Runner.xcworkspace` in Xcode
2. In the Project Navigator, select the **Runner** project (top-level blue icon)
3. Click the **+** button at the bottom of the Targets list
4. Choose **iOS** → **Share Extension** → **Next**
5. Configure the extension:
   - **Product Name**: `ShareExtension`
   - **Language**: Swift
   - **Embed in Application**: Runner
   - Click **Finish**
6. When asked "Activate 'ShareExtension' scheme?", click **Cancel** (we'll use the main Runner scheme)

This creates a new `ShareExtension` folder with:
- `ShareViewController.swift` — the UI that appears when sharing
- `MainInterface.storyboard` — the default UI (we'll customize this)
- `Info.plist` — extension configuration

---

## Step 2: Configure What Content Types to Accept

Edit `ShareExtension/Info.plist`:

```xml
<key>NSExtension</key>
<dict>
    <key>NSExtensionAttributes</key>
    <dict>
        <key>NSExtensionActivationRule</key>
        <dict>
            <!-- Accept up to 10 items -->
            <key>NSExtensionActivationSupportsImageWithMaxCount</key>
            <integer>10</integer>
            <key>NSExtensionActivationSupportsMovieWithMaxCount</key>
            <integer>10</integer>
            <key>NSExtensionActivationSupportsWebURLWithMaxCount</key>
            <integer>1</integer>
            <key>NSExtensionActivationSupportsText</key>
            <true/>
            <key>NSExtensionActivationSupportsFileWithMaxCount</key>
            <integer>10</integer>
        </dict>
    </dict>
    <key>NSExtensionMainStoryboard</key>
    <string>MainInterface</string>
    <key>NSExtensionPointIdentifier</key>
    <string>com.apple.share-services</string>
</dict>
```

This makes ChitChat appear when users share:
- Photos/images (up to 10)
- Videos (up to 10)
- Web URLs (1 at a time)
- Text
- Files/documents (up to 10)

---

## Step 3: Share App Groups (for data sharing between app and extension)

The Share Extension and main ChitChat app need to share data (contact list, recent conversations).

### 3a. Enable App Groups

1. In Xcode, select the **Runner** target
2. Go to **Signing & Capabilities**
3. Click **+ Capability** → **App Groups**
4. Click **+** to add a new group: `group.com.edhost.chitchat.shared`
5. Repeat for the **ShareExtension** target

### 3b. Create Shared Defaults Helper

Create `ios/Runner/Shared/SharedDefaults.swift`:

```swift
import Foundation

/// Shared UserDefaults between the main app and Share Extension.
/// Recent contacts and user info are stored here so the extension
/// can show ChitChat contacts without launching the full app.
class SharedDefaults {
    static let suiteName = "group.com.edhost.chitchat.shared"
    static let shared = UserDefaults(suiteName: suiteName)!
    
    // Keys
    static let currentUserIDKey = "currentUserID"
    static let currentUserNameKey = "currentUserName"
    static let recentContactsKey = "recentContacts" // JSON array
    
    /// Save the current user (called from Flutter via method channel)
    static func setCurrentUser(uid: String, name: String) {
        shared.set(uid, forKey: currentUserIDKey)
        shared.set(name, forKey: currentUserNameKey)
    }
    
    /// Save recent contacts (called from Flutter)
    /// Format: [{"uid": "...", "name": "...", "avatar": "https://..."}]
    static func setRecentContacts(_ contacts: [[String: String]]) {
        if let data = try? JSONSerialization.data(withJSONObject: contacts) {
            shared.set(data, forKey: recentContactsKey)
        }
    }
    
    static func getCurrentUserID() -> String? {
        return shared.string(forKey: currentUserIDKey)
    }
    
    static func getRecentContacts() -> [[String: String]] {
        guard let data = shared.data(forKey: recentContactsKey),
              let contacts = try? JSONSerialization.jsonObject(with: data) as? [[String: String]] else {
            return []
        }
        return contacts
    }
}
```

Add this file to **both** the Runner and ShareExtension targets (check both boxes in the Target Membership panel).

---

## Step 4: Implement the Share Extension UI

Replace `ShareExtension/ShareViewController.swift`:

```swift
import UIKit
import Social
import MobileCoreServices
import UniformTypeIdentifiers

/// The Share Extension UI that appears when users tap ChitChat in the share sheet.
/// Shows recent ChitChat contacts and allows sending the shared content to them.
class ShareViewController: UIViewController, UITableViewDelegate, UITableViewDataSource {
    
    private var tableView: UITableView!
    private var contacts: [[String: String]] = []
    private var sharedItems: [SharedItem] = []
    
    override func viewDidLoad() {
        super.viewDidLoad()
        
        view.backgroundColor = .systemBackground
        
        // Navigation bar
        navigationItem.title = "Send to ChitChat"
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .cancel,
            target: self,
            action: #selector(cancel)
        )
        
        // Table view for contacts
        tableView = UITableView(frame: view.bounds, style: .plain)
        tableView.delegate = self
        tableView.dataSource = self
        tableView.register(ContactCell.self, forCellReuseIdentifier: "ContactCell")
        view.addSubview(tableView)
        
        // Load recent contacts from shared defaults
        contacts = SharedDefaults.getRecentContacts()
        
        // Extract shared content
        loadSharedContent()
    }
    
    @objc private func cancel() {
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
    
    private func loadSharedContent() {
        guard let items = extensionContext?.inputItems as? [NSExtensionItem] else { return }
        
        let group = DispatchGroup()
        
        for item in items {
            guard let attachments = item.attachments else { continue }
            for provider in attachments {
                if provider.hasItemConformingToTypeIdentifier(UTType.image.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.image.identifier, options: nil) { data, error in
                        if let url = data as? URL {
                            self.sharedItems.append(SharedItem(type: .image, url: url))
                        } else if let image = data as? UIImage, let jpegData = image.jpegData(compressionQuality: 0.8) {
                            let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".jpg")
                            try? jpegData.write(to: tempURL)
                            self.sharedItems.append(SharedItem(type: .image, url: tempURL))
                        }
                        group.leave()
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.movie.identifier, options: nil) { data, error in
                        if let url = data as? URL {
                            self.sharedItems.append(SharedItem(type: .video, url: url))
                        }
                        group.leave()
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.url.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.url.identifier, options: nil) { data, error in
                        if let url = data as? URL {
                            self.sharedItems.append(SharedItem(type: .url, url: url))
                        }
                        group.leave()
                    }
                } else if provider.hasItemConformingToTypeIdentifier(UTType.text.identifier) {
                    group.enter()
                    provider.loadItem(forTypeIdentifier: UTType.text.identifier, options: nil) { data, error in
                        if let text = data as? String {
                            self.sharedItems.append(SharedItem(type: .text, text: text))
                        }
                        group.leave()
                    }
                }
            }
        }
        
        group.notify(queue: .main) {
            self.tableView.reloadData()
        }
    }
    
    // MARK: - TableView
    
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return contacts.count
    }
    
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "ContactCell", for: indexPath) as! ContactCell
        let contact = contacts[indexPath.row]
        cell.configure(name: contact["name"] ?? "", avatar: contact["avatar"])
        return cell
    }
    
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let contact = contacts[indexPath.row]
        guard let recipientUID = contact["uid"] else { return }
        
        // Save shared content to app group container for the main app to pick up
        saveSharedContentForMainApp(recipientUID: recipientUID)
        
        // Open the main app with a deep link to the chat
        openMainApp(recipientUID: recipientUID)
        
        // Complete the share
        extensionContext?.completeRequest(returningItems: [], completionHandler: nil)
    }
    
    private func saveSharedContentForMainApp(recipientUID: String) {
        let containerURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: SharedDefaults.suiteName)!
        let sharedFolder = containerURL.appendingPathComponent("SharedContent")
        try? FileManager.default.createDirectory(at: sharedFolder, withIntermediateDirectories: true)
        
        // Save each item to the shared folder
        var savedFiles: [[String: String]] = []
        for item in sharedItems {
            if let url = item.url {
                let destURL = sharedFolder.appendingPathComponent(url.lastPathComponent)
                try? FileManager.default.copyItem(at: url, to: destURL)
                savedFiles.append(["type": item.type.rawValue, "path": destURL.path])
            } else if let text = item.text {
                savedFiles.append(["type": "text", "text": text])
            }
        }
        
        // Write manifest
        let manifest: [String: Any] = [
            "recipientUID": recipientUID,
            "items": savedFiles,
            "timestamp": Date().timeIntervalSince1970
        ]
        let manifestURL = sharedFolder.appendingPathComponent("manifest.json")
        if let data = try? JSONSerialization.data(withJSONObject: manifest) {
            try? data.write(to: manifestURL)
        }
    }
    
    private func openMainApp(recipientUID: String) {
        // Deep link: chitchat://chat/<uid>?fromShare=true
        let urlString = "chitchat://chat/\(recipientUID)?fromShare=true"
        if let url = URL(string: urlString) {
            var responder: UIResponder? = self
            while responder != nil {
                if let application = responder as? UIApplication {
                    application.open(url, options: [:], completionHandler: nil)
                    return
                }
                responder = responder?.next
            }
            // iOS 18+ extension context
            extensionContext?.open(url, completionHandler: nil)
        }
    }
}

// MARK: - Models

struct SharedItem {
    enum ItemType: String {
        case image, video, url, text
    }
    let type: ItemType
    let url: URL?
    let text: String?
    
    init(type: ItemType, url: URL) {
        self.type = type
        self.url = url
        self.text = nil
    }
    
    init(type: ItemType, text: String) {
        self.type = type
        self.url = nil
        self.text = text
    }
}

// MARK: - Contact Cell

class ContactCell: UITableViewCell {
    private let avatarView = UIImageView()
    private let nameLabel = UILabel()
    
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        
        avatarView.contentMode = .scaleAspectFill
        avatarView.clipsToBounds = true
        avatarView.layer.cornerRadius = 25
        avatarView.backgroundColor = .systemGray5
        contentView.addSubview(avatarView)
        
        nameLabel.font = .systemFont(ofSize: 16, weight: .medium)
        contentView.addSubview(nameLabel)
        
        avatarView.translatesAutoresizingMaskIntoConstraints = false
        nameLabel.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            avatarView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 16),
            avatarView.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: 50),
            avatarView.heightAnchor.constraint(equalToConstant: 50),
            
            nameLabel.leadingAnchor.constraint(equalTo: avatarView.trailingAnchor, constant: 12),
            nameLabel.centerYAnchor.constraint(equalTo: contentView.centerYAnchor),
            nameLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -16),
        ])
    }
    
    required init?(coder: NSCoder) { fatalError() }
    
    func configure(name: String, avatar: String?) {
        nameLabel.text = name
        if let avatarURL = avatar, let url = URL(string: avatarURL) {
            URLSession.shared.dataTask(with: url) { data, _, _ in
                if let data = data, let image = UIImage(data: data) {
                    DispatchQueue.main.async {
                        self.avatarView.image = image
                    }
                }
            }.resume()
        } else {
            avatarView.image = nil
        }
    }
}
```

---

## Step 5: Update Flutter to Populate Recent Contacts

Add a method channel to sync recent contacts from Flutter to the share extension.

### 5a. iOS Native Side

Edit `ios/Runner/AppDelegate.swift` and add this after `application(_:didFinishLaunchingWithOptions:)`:

```swift
import UIKit
import Flutter

@main
@objc class AppDelegate: FlutterAppDelegate {
    override func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        let controller = window?.rootViewController as! FlutterViewController
        
        // Share extension sync channel
        let shareChannel = FlutterMethodChannel(
            name: "com.edhost.chitchat/share",
            binaryMessenger: controller.binaryMessenger
        )
        shareChannel.setMethodCallHandler { call, result in
            if call.method == "syncRecentContacts" {
                guard let args = call.arguments as? [String: Any],
                      let contacts = args["contacts"] as? [[String: String]] else {
                    result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                    return
                }
                SharedDefaults.setRecentContacts(contacts)
                result(nil)
            } else if call.method == "syncCurrentUser" {
                guard let args = call.arguments as? [String: String],
                      let uid = args["uid"],
                      let name = args["name"] else {
                    result(FlutterError(code: "INVALID_ARGS", message: nil, details: nil))
                    return
                }
                SharedDefaults.setCurrentUser(uid: uid, name: name)
                result(nil)
            } else {
                result(FlutterMethodNotImplemented)
            }
        }
        
        GeneratedPluginRegistrant.register(with: self)
        return super.application(application, didFinishLaunchingWithOptions: launchOptions)
    }
}
```

### 5b. Flutter Side

Create `lib/core/platform/share_extension_service.dart`:

```dart
import 'package:flutter/services.dart';

/// Syncs recent contacts and user info to the iOS Share Extension via App Groups.
class ShareExtensionService {
  static const _channel = MethodChannel('com.edhost.chitchat/share');

  /// Call this whenever the user's recent contacts change (after a new message,
  /// or when the app starts). The Share Extension will show these contacts.
  static Future<void> syncRecentContacts(
    List<Map<String, String>> contacts,
  ) async {
    try {
      await _channel.invokeMethod('syncRecentContacts', {'contacts': contacts});
    } catch (e) {
      // Android doesn't have this channel — ignore
    }
  }

  /// Call this after login to store the current user's UID and name.
  static Future<void> syncCurrentUser(String uid, String name) async {
    try {
      await _channel.invokeMethod('syncCurrentUser', {'uid': uid, 'name': name});
    } catch (e) {
      // Android doesn't have this channel
    }
  }
}
```

Then call it in your app:

```dart
// After login (in auth flow):
await ShareExtensionService.syncCurrentUser(user.uid, user.displayName ?? '');

// After loading recent chats (in home screen or chat repository):
final recentContacts = chats.take(10).map((chat) => {
  'uid': chat.otherUid,
  'name': chat.otherName,
  'avatar': chat.otherAvatar ?? '',
}).toList();
await ShareExtensionService.syncRecentContacts(recentContacts);
```

---

## Step 6: Handle Shared Content in Main App

When the Share Extension opens the main app via deep link (`chitchat://chat/<uid>?fromShare=true`), the app should:

1. Read the shared content from the App Group container
2. Navigate to the chat with that contact
3. Attach the shared photos/videos/text to the message input

Add this to your deep link handler (wherever you handle `chitchat://` URLs):

```dart
if (uri.path.startsWith('/chat/') && uri.queryParameters['fromShare'] == 'true') {
  final recipientUID = uri.pathSegments[1];
  final sharedContent = await _loadSharedContent();
  if (sharedContent != null) {
    // Navigate to chat and attach content
    context.go('/chats/$recipientUID', extra: {'sharedContent': sharedContent});
  }
}

Future<Map<String, dynamic>?> _loadSharedContent() async {
  // Read manifest.json from App Group container
  // Parse the shared items and return them
  // Then delete the files so they're not re-processed
}
```

---

## Step 7: Configure URL Scheme (Deep Links)

Add the `chitchat://` URL scheme to `Info.plist`:

```xml
<key>CFBundleURLTypes</key>
<array>
    <dict>
        <key>CFBundleURLName</key>
        <string>com.edhost.chitchat</string>
        <key>CFBundleURLSchemes</key>
        <array>
            <string>chitchat</string>
        </array>
    </dict>
</array>
```

---

## Step 8: Test

1. Build and run the app on a device (**Share Extensions don't work in Simulator fully**)
2. Log in and use the app normally so recent contacts are populated
3. Open **Photos** app, select a photo, tap **Share**
4. **ChitChat** should appear in the bottom app row
5. Tap ChitChat → see your recent contacts → tap one → photo is sent!

---

## Tips

- **Frequent contacts:** iOS automatically ranks apps in the share sheet based on how often users share to them. The more users share via ChitChat, the higher it appears.
- **Suggested contacts at top:** The WhatsApp-style contact suggestions at the very top (above the app icons) are powered by iOS **Siri Suggestions**. To enable this, donate `INSendMessageIntent` interactions whenever users send messages. See [Apple's Siri documentation](https://developer.apple.com/documentation/sirikit/donating_shortcuts).
- **Android:** The equivalent on Android is a **Share Target** declared in `AndroidManifest.xml` with intent filters for `android.intent.action.SEND`.

---

## Next Steps

1. Implement the Share Extension following this guide
2. Add Siri Suggestions (INSendMessageIntent donations) to show ChitChat contacts at the very top of the share sheet
3. Test thoroughly on a real device

This will make ChitChat feel as integrated into iOS as WhatsApp!
