import 'package:url_launcher/url_launcher.dart';

/// Opens a web page outside the app. Tests use a fake.
abstract class LinkOpener {
  /// Returns false if no browser could open the link.
  Future<bool> open(Uri link);
}

/// Opens the link in the phone's own browser.
class BrowserLinkOpener implements LinkOpener {
  const BrowserLinkOpener();

  @override
  Future<bool> open(Uri link) => launchUrl(link, mode: LaunchMode.externalApplication);
}
