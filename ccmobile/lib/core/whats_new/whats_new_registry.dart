import 'package:ionicons/ionicons.dart';
import 'package:material_ui/material_ui.dart';

import '../routing/routes.dart';

/// The "What's new" collection: every user-facing feature we ship.
///
/// HOW TO ADD ENTRIES (do this with every build/release):
/// 1. Add a new [WhatsNewRelease] at the TOP of [whatsNewReleases] (newest
///    first). Use the version/build date as its `id`, e.g. '2027.01.15'.
/// 2. Add one [WhatsNewFeature] per feature. Its `id` must be unique across
///    the whole registry and never change once shipped (it is what we store
///    as "seen" on the phone). Copy is 1-2 plain sentences, user-facing.
/// 3. Set `brand` when a feature only exists in one app, and `route` (a
///    go_router path from [Routes]) when the user can try it from a screen.
/// 4. Small follow-ups in the same release: append to that release's list
///    only if it has not shipped yet. Once shipped, start a new release so
///    people who already saw the old one get the new cards.
///
/// Users see the features they have not seen yet, once, after signing in.
/// Settings > What's new always lists everything.
enum WhatsNewBrand {
  both,
  messenger,
  business;

  bool appliesTo({required bool isBusiness}) => switch (this) {
    both => true,
    messenger => !isBusiness,
    business => isBusiness,
  };
}

class WhatsNewFeature {
  const WhatsNewFeature({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
    required this.color,
    this.brand = WhatsNewBrand.both,
    this.route,
  });

  final String id;
  final String title;
  final String description;
  final IconData icon;

  /// Accent for the icon gradient.
  final Color color;
  final WhatsNewBrand brand;

  /// Where "Try it" goes (a [Routes] path), if there is a screen for it.
  final String? route;
}

class WhatsNewRelease {
  const WhatsNewRelease({
    required this.id,
    required this.title,
    required this.features,
  });

  final String id;
  final String title;
  final List<WhatsNewFeature> features;

  List<WhatsNewFeature> forBrand({required bool isBusiness}) => [
    for (final f in features)
      if (f.brand.appliesTo(isBusiness: isBusiness)) f,
  ];
}

/// Newest release first.
const List<WhatsNewRelease> whatsNewReleases = [
  WhatsNewRelease(
    id: '2026.12.27',
    title: 'Shopping, status and privacy upgrades',
    features: [
      // Chats: stickers and audio files.
      WhatsNewFeature(
        id: 'stickers',
        title: 'Make your own stickers',
        description: 'Turn a photo into a sticker, or pick 3-5 seconds of a video. Open the sticker button in a chat, tap Create, and send it. Tap a sticker someone sent to keep it.',
        icon: Icons.sticky_note_2_outlined,
        color: Color(0xFFEC4899),
      ),
      WhatsNewFeature(
        id: 'audio-files',
        title: 'Play audio files in the chat',
        description: 'Songs and recordings you send as files now play right in the chat, with a progress line you can drag and a speed button.',
        icon: Ionicons.musicalNotesOutline,
        color: Color(0xFF8B5CF6),
      ),
      WhatsNewFeature(
        id: 'disappearing-messages',
        title: 'Disappearing messages',
        description: 'Choose how long new messages stay in a chat: 1 hour, 6 hours or 24 hours. Open the chat info, or set a timer for all new chats in Settings > Privacy. In groups, admins choose.',
        icon: Ionicons.timerOutline,
        color: Color(0xFF14B8A6),
      ),
      WhatsNewFeature(
        id: 'polls-plus',
        title: 'Better polls',
        description: 'Make a poll anonymous, give it a closing time, or let people rank the options. See results with percentages and the winner, post a poll later, and remind people who have not voted.',
        icon: Ionicons.statsChartOutline,
        color: Color(0xFF3B82F6),
      ),
      WhatsNewFeature(
        id: 'gifs',
        title: 'Send GIFs',
        description: 'Tap the GIF button next to the message box to browse trending GIFs or search for one, then tap to send.',
        icon: Icons.gif_box_outlined,
        color: Color(0xFFF43F5E),
      ),
      // Business: shopping and orders.
      WhatsNewFeature(
        id: 'shop-in-chat',
        title: 'Shop right in the chat',
        description: 'Browse a business catalog without leaving the conversation, add items to your cart and check out.',
        icon: Ionicons.bagHandleOutline,
        color: Color(0xFF6366F1),
        brand: WhatsNewBrand.business,
      ),
      WhatsNewFeature(
        id: 'delivery-map',
        title: 'Delivery location on a map',
        description:
            'Pick where your order should arrive by dropping a pin on the map.',
        icon: Ionicons.locationOutline,
        color: Color(0xFF10B981),
        brand: WhatsNewBrand.business,
      ),
      WhatsNewFeature(
        id: 'demo-payment',
        title: 'Pay and get a receipt',
        description:
            'Try the new demo payment step and get a receipt for every order.',
        icon: Ionicons.receiptOutline,
        color: Color(0xFFF59E0B),
        brand: WhatsNewBrand.business,
      ),
      WhatsNewFeature(
        id: 'live-order-status',
        title: 'Live order status',
        description: 'A status bar at the top of the chat follows your order, and order cards show each step.',
        icon: Ionicons.cubeOutline,
        color: Color(0xFF0EA5E9),
        brand: WhatsNewBrand.business,
      ),
      // Business: plans.
      WhatsNewFeature(
        id: 'business-plans',
        title: 'Business plans',
        description: 'Open Subscription in Settings to compare plans, with cloud backup of your chats and more agents.',
        icon: Ionicons.ribbonOutline,
        color: Color(0xFFF97316),
        brand: WhatsNewBrand.business,
        route: Routes.subscription,
      ),
      WhatsNewFeature(
        id: 'cloud-backup',
        title: 'Cloud backup and restore',
        description: 'Back up your chats to the cloud, then restore them when you sign in on a new phone.',
        icon: Ionicons.cloudUploadOutline,
        color: Color(0xFF6366F1),
        brand: WhatsNewBrand.business,
        route: Routes.chatHistory,
      ),
      // Both apps.
      WhatsNewFeature(
        id: 'keep-chats',
        title: 'Keep your chats on this phone',
        description: 'Messages leave our servers after 72 hours. Save them on this phone from Settings > Chat history.',
        icon: Ionicons.phonePortraitOutline,
        color: Color(0xFF16A34A),
        route: Routes.chatHistory,
      ),
      WhatsNewFeature(
        id: 'hidden-group-messages',
        title: 'Hidden group messages',
        description: 'Choose who in a group can see a message. Everyone else will not know it exists.',
        icon: Ionicons.eyeOffOutline,
        color: Color(0xFF7C3AED),
      ),
      WhatsNewFeature(
        id: 'anonymous-group-messages',
        title: 'Anonymous group messages',
        description: 'Send a message to a group without your name on it.',
        icon: Ionicons.glassesOutline,
        color: Color(0xFF475569),
      ),
      WhatsNewFeature(
        id: 'group-mentions',
        title: '@mentions in groups',
        description: 'Type "@" to mention someone. When you are mentioned, an "@" shows in your chat list.',
        icon: Ionicons.atOutline,
        color: Color(0xFF3E92CC),
      ),
      WhatsNewFeature(
        id: 'status-reply-thumbnails',
        title: 'Status replies with a preview',
        description: 'Replies to a status now show a small thumbnail of the status you answered.',
        icon: Ionicons.imageOutline,
        color: Color(0xFFEC4899),
      ),
      WhatsNewFeature(
        id: 'status-reshared',
        title: 'Reshared label',
        description: 'Statuses that were shared on from someone else are now marked as reshared.',
        icon: Ionicons.repeatOutline,
        color: Color(0xFF14B8A6),
      ),
      WhatsNewFeature(
        id: 'status-cards',
        title: 'Status cards',
        description:
            'See updates as big cards with live previews, like a social feed.',
        icon: Ionicons.albumsOutline,
        color: Color(0xFFF43F5E),
        route: Routes.updates,
      ),
      WhatsNewFeature(
        id: 'my-status-edit',
        title: 'Manage your status',
        description: 'In My status, tap Edit to select several updates, then share, forward or delete them.',
        icon: Ionicons.checkmarkCircleOutline,
        color: Color(0xFF22C55E),
        route: Routes.myStatuses,
      ),
      WhatsNewFeature(
        id: 'status-viewer-pause',
        title: 'Pause button on statuses',
        description: 'Tap the centre of a status to pause it, and tap again to carry on.',
        icon: Ionicons.pauseCircleOutline,
        color: Color(0xFF8B5CF6),
      ),
      WhatsNewFeature(
        id: 'video-call-zoom',
        title: 'Pinch to zoom in video calls',
        description:
            'Pinch with two fingers to zoom your camera during a video call.',
        icon: Ionicons.expandOutline,
        color: Color(0xFF0EA5E9),
      ),
      WhatsNewFeature(
        id: 'video-call-data-saver',
        title: 'Video call data saver',
        description: 'Use less data on video calls. Turn it on in Settings > Storage and data.',
        icon: Ionicons.speedometerOutline,
        color: Color(0xFFF59E0B),
        route: Routes.storage,
      ),
      WhatsNewFeature(
        id: 'swipe-close-keyboard',
        title: 'Swipe down to close the keyboard',
        description: 'Drag down anywhere on a screen to put the keyboard away.',
        icon: Ionicons.chevronDownCircleOutline,
        color: Color(0xFF64748B),
      ),
      WhatsNewFeature(
        id: 'group-invite-links',
        title: 'Group invite links',
        description: 'Open a group link and ChitChat shows a join sheet with the friends already in the group.',
        icon: Ionicons.linkOutline,
        color: Color(0xFF3E92CC),
      ),
      WhatsNewFeature(
        id: 'ios-share-recents',
        title: 'Share to recent chats (iPhone)',
        description: 'The iPhone share sheet now lists your recent chats so you can send in one tap.',
        icon: Ionicons.shareOutline,
        color: Color(0xFF2563EB),
      ),
      WhatsNewFeature(
        id: 'contact-names-sync',
        title: 'Contact names on all your devices',
        description: 'The names you give contacts follow your account to your other devices.',
        icon: Ionicons.peopleOutline,
        color: Color(0xFF10B981),
      ),
      WhatsNewFeature(
        id: 'liquid-glass-tab-bar',
        title: 'Liquid glass tab bar',
        description: 'The bottom bar is now floating glass that your chats scroll underneath.',
        icon: Ionicons.sparklesOutline,
        color: Color(0xFF06B6D4),
      ),
      WhatsNewFeature(
        id: 'smaller-send-button',
        title: 'A tidier send button',
        description:
            'The send button is smaller, so there is more room to type.',
        icon: Ionicons.sendOutline,
        color: Color(0xFF3E92CC),
      ),
      WhatsNewFeature(
        id: 'ios-delivery-ticks',
        title: 'Delivery ticks when the app is closed (iPhone)',
        description: 'People now see your message as delivered even when ChitChat is closed on your iPhone.',
        icon: Ionicons.checkmarkDoneOutline,
        color: Color(0xFF16A34A),
      ),
      // Chats: starred messages, search and view once media.
      WhatsNewFeature(
        id: 'starred_messages',
        title: 'Star the messages that matter',
        description: 'Hold a message and choose Star. Starred messages stay in Settings > Starred messages, even after the chat clears them after 72 hours.',
        icon: Ionicons.star,
        color: Color(0xFFF5B301),
        route: Routes.starred,
      ),
      WhatsNewFeature(
        id: 'chat_search',
        title: 'Search inside a chat',
        description: 'Open the chat menu and tap Search. Jump between matches with the arrows, and see which one you are on.',
        icon: Ionicons.searchOutline,
        color: Color(0xFF3E92CC),
      ),
      WhatsNewFeature(
        id: 'message_search',
        title: 'Search all your messages',
        description: 'Type in the search box on the Chats tab to find messages saved on this phone, not only chat names. Tap one to open the chat at that message.',
        icon: Ionicons.chatbubblesOutline,
        color: Color(0xFF22C55E),
      ),
      WhatsNewFeature(
        id: 'view_once_media',
        title: 'View once photos and videos',
        description: 'Before you send a single photo or video, tap the 1 button. They can open it one time, and it cannot be forwarded or saved. You see when it is opened.',
        icon: Ionicons.timerOutline,
        color: Color(0xFF8E5CD9),
      ),
      WhatsNewFeature(
        id: 'least_data',
        title: 'Use the least possible data',
        description: 'One switch in Settings > Storage and data. Photos and videos are sent smaller, nothing downloads by itself on mobile data, and chat history and contacts sync on Wi-Fi only.',
        icon: Ionicons.leafOutline,
        color: Color(0xFF0F9F6E),
        route: Routes.storage,
      ),
      WhatsNewFeature(
        id: 'auto_download',
        title: 'Choose what downloads by itself',
        description: 'Pick Never, Wi-Fi, or Wi-Fi and mobile data for photos, audio, videos and documents. What waits shows a tap-to-download tile with its size.',
        icon: Ionicons.cloudDownloadOutline,
        color: Color(0xFF3B82F6),
        route: Routes.storage,
      ),
      WhatsNewFeature(
        id: 'hd_upload',
        title: 'HD photos and smaller videos',
        description: 'Tap HD before you send a photo or video to keep more detail. Normal sends are made smaller to save data, and Storage and data shows how much you saved this month.',
        icon: Ionicons.imageOutline,
        color: Color(0xFFF59E0B),
        route: Routes.storage,
      ),
      WhatsNewFeature(
        id: 'my_usage',
        title: 'My ChitChat usage',
        description: 'See the data this phone used and saved, messages, call minutes, your busiest chats, and what takes space on your phone, with a Clear button for each. It is measured on your phone only.',
        icon: Ionicons.pieChartOutline,
        color: Color(0xFFEC4899),
        route: Routes.usage,
      ),
      // Privacy and security.
      WhatsNewFeature(
        id: 'privacy-centre',
        title: 'Privacy centre',
        description: 'One place to choose who can message you, call you, add you to groups and see your photo, status and last seen. Choose "My contacts" or "Nobody" for new chats. Chats you already have keep working.',
        icon: Icons.shield_outlined,
        color: Color(0xFF0EA5E9),
        route: Routes.privacy,
      ),
      WhatsNewFeature(
        id: 'encryption-info',
        title: 'How your chats are protected',
        description: 'A plain explanation of what is encrypted, how long messages stay on our servers and what we cannot yet do. Calls now say "Encrypted in transit".',
        icon: Icons.enhanced_encryption_outlined,
        color: Color(0xFF22C55E),
        route: Routes.encryption,
      ),
      WhatsNewFeature(
        id: 'data-permissions',
        title: 'Data and permissions',
        description: 'See what ChitChat stores, check which phone permissions are on, and download a copy of your data.',
        icon: Icons.storage_outlined,
        color: Color(0xFF64748B),
        route: Routes.dataPermissions,
      ),
      WhatsNewFeature(
        id: 'two-step-pin',
        title: 'Two-step verification',
        description: 'Add a 6-digit PIN. Anyone registering your number on a new phone needs it as well as the text message code.',
        icon: Icons.pin_outlined,
        color: Color(0xFF6366F1),
        route: Routes.twoStep,
      ),
      WhatsNewFeature(
        id: 'security-alerts',
        title: 'Sign-in alerts and Security activity',
        description: 'Get an alert when a new device signs in to your account, review recent activity, and tap "Secure my account" if it was not you.',
        icon: Icons.notifications_active_outlined,
        color: Color(0xFFF59E0B),
        route: Routes.securityActivity,
      ),
      WhatsNewFeature(
        id: 'device-names',
        title: 'Rename and hide devices',
        description: 'Give each linked device a name you recognise, or hide ones you do not want in the list.',
        icon: Icons.devices_other_outlined,
        color: Color(0xFF14B8A6),
        route: Routes.linkedDevices,
      ),
      WhatsNewFeature(
        id: 'scam-warnings',
        title: 'Scam protection',
        description: 'ChitChat warns you about first-time money requests, links that look fake, names that copy your contacts, and messages sent to many people at once.',
        icon: Icons.gpp_maybe_outlined,
        color: Color(0xFFEF4444),
      ),
      WhatsNewFeature(
        id: 'verified-business',
        title: 'Verified businesses',
        description: 'Businesses we have checked get a blue tick. Request yours from the business profile.',
        icon: Icons.verified_outlined,
        color: Color(0xFF1D9BF0),
        route: Routes.businessProfile,
        brand: WhatsNewBrand.business,
      ),
      // Status: close friends, stickers, audio, scheduling, drafts and insights.
      WhatsNewFeature(
        id: 'status-close-friends',
        title: 'Close friends for status',
        description: 'Make a list of people for statuses that are just for them. They see a green ring around your photo. Nobody is told they are on the list.',
        icon: Icons.star_rounded,
        color: Color(0xFF22C55E),
        route: Routes.myStatuses,
      ),
      WhatsNewFeature(
        id: 'status-polls-questions',
        title: 'Polls and questions on status',
        description: 'Add a poll or an "Ask me anything" box to a status. People vote and see live results. Their answers come to you privately.',
        icon: Icons.poll_outlined,
        color: Color(0xFF7C3AED),
      ),
      WhatsNewFeature(
        id: 'status-stickers',
        title: 'Links, places, GIFs and stickers on status',
        description: 'Add a link people can tap, a place that opens on the map, a GIF, or your own stickers. Move, resize and turn them like text.',
        icon: Icons.sticky_note_2_outlined,
        color: Color(0xFF1A7FE8),
      ),
      WhatsNewFeature(
        id: 'status-audio',
        title: 'Audio behind your status',
        description: 'Add a 15 second clip of a song or sound from your phone to a photo or text status. It plays while people watch.',
        icon: Icons.music_note_rounded,
        color: Color(0xFFEC4899),
      ),
      WhatsNewFeature(
        id: 'status-post-later',
        title: 'Post status later',
        description: 'Pick a date and time and your status goes up by itself. See, change or cancel scheduled statuses in My status.',
        icon: Icons.schedule_rounded,
        color: Color(0xFFF59E0B),
        route: Routes.myStatuses,
      ),
      WhatsNewFeature(
        id: 'status-drafts',
        title: 'Status drafts',
        description: 'Not ready to post? Save a draft and carry on later from My status. Leaving the editor asks if you want to keep it.',
        icon: Icons.bookmark_add_outlined,
        color: Color(0xFF14B8A6),
        route: Routes.myStatuses,
      ),
      WhatsNewFeature(
        id: 'status-insights',
        title: 'Status insights',
        description: 'See views, reach, replies, reactions, link taps and poll results for each status, and your totals for the last 7 days.',
        icon: Icons.insights_rounded,
        color: Color(0xFF3B82F6),
        route: Routes.myStatuses,
      ),
      // Personalisation.
      WhatsNewFeature(
        id: 'colour-themes',
        title: 'Colour themes',
        description: 'Pick Ocean, Emerald, Sunset, Rose, Violet, Graphite, Gold or Midnight and see a preview before you apply it. Works with light and dark mode.',
        icon: Icons.palette_outlined,
        color: Color(0xFF7C4DFF),
        route: Routes.themeGallery,
      ),
      WhatsNewFeature(
        id: 'chat-style',
        title: 'Your own chat style',
        description: 'Change the colour of your bubbles (even a gradient), the corners, and the text size. Set it for every chat, or open a chat\'s info and choose Chat theme for just that chat.',
        icon: Icons.chat_bubble_outline_rounded,
        color: Color(0xFF1D7FD1),
        route: Routes.chatStyle,
      ),
      WhatsNewFeature(
        id: 'chat-backgrounds',
        title: 'Chat backgrounds',
        description: 'Choose a colour, gradient, pattern or a slowly moving background, or use your own photo. In dark mode you can dim it. Motion pauses when Reduce motion or the data saver is on.',
        icon: Icons.wallpaper_rounded,
        color: Color(0xFF14B8A6),
        route: Routes.chatBackgrounds,
      ),
      WhatsNewFeature(
        id: 'notification-sounds',
        title: 'Notification sounds',
        description: 'Choose a sound for messages and groups, a ringtone for calls, and a different sound for one chat.',
        icon: Icons.music_note_outlined,
        color: Color(0xFFF59E0B),
        route: Routes.notificationSounds,
      ),
      WhatsNewFeature(
        id: 'app-icons',
        title: 'App icons',
        description: 'Change the icon on your home screen: Neon, Midnight, Sunset, Mono or Daylight.',
        icon: Icons.apps_rounded,
        color: Color(0xFFEC4899),
        route: Routes.appIcon,
      ),
      WhatsNewFeature(
        id: 'profile-style',
        title: 'Profile effects and animated photo',
        description: 'Add a glowing ring around your photo, a header colour, and a 5 second looping video that plays on your profile page. Find it in Edit profile > Profile style.',
        icon: Icons.auto_awesome_outlined,
        color: Color(0xFF8B5CF6),
        route: Routes.profileStyle,
      ),
      WhatsNewFeature(
        id: 'sticker-packs',
        title: 'Sticker packs',
        description: 'New built-in stickers: faces, symbols and words. Open the sticker button in a chat and choose a pack.',
        icon: Icons.emoji_emotions_outlined,
        color: Color(0xFFFFB300),
      ),
    ],
  ),
];
