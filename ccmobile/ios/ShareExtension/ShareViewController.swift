import share_handler_ios_models

/// The Share Extension: share_handler serialises the payload into the App
/// Group container and deep-links the main app via ShareMedia-<bundleId>.
/// No custom UI needed — the full ChitChat contact picker handles everything.
class ShareViewController: ShareHandlerIosViewController {}
