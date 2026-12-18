import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'design_tokens.dart';

/// The site's front page, one level above the browser version ([page] is
/// its address, voicelab.site/app/). A copy served from the top of a host
/// has nothing above it, so that one goes to the public site.
Uri websiteAddress(Uri page) {
  final app = page.resolve('.'), site = page.resolve('../');
  return site.path == app.path ? Uri.parse('https://voicelab.site/') : site;
}

/// Leaves the browser version for the website, in the same tab.
Future<void> openWebsite(BuildContext context) async {
  final messenger = ScaffoldMessenger.of(context);
  final address = websiteAddress(Uri.base);
  var opened = false;
  try {
    opened = await launchUrl(address, webOnlyWindowName: '_self');
  } catch (_) {}
  if (!opened) {
    messenger.showSnackBar(
      SnackBar(content: Text('Couldn\'t open the website. It\'s at $address')),
    );
  }
}

/// The way back to the website at the foot of the side rail: a labelled
/// button on the wide rail, the icon over its label on the narrow one.
class WebsiteRailButton extends StatelessWidget {
  const WebsiteRailButton({
    super.key,
    required this.extended,
    required this.onPressed,
  });
  final bool extended;
  final VoidCallback onPressed;

  static const _icon = Icon(Icons.arrow_back_rounded, size: 20);

  @override
  Widget build(BuildContext context) {
    final colour = Theme.of(context).colorScheme.onSurfaceVariant;
    if (extended) {
      // As wide as the rail, so the icon and label line up with the
      // destinations above.
      return Container(
        width: 256,
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: 12, bottom: 12),
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: colour,
            padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 14, 8),
          ),
          onPressed: onPressed,
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _icon,
              SizedBox(width: 30),
              Flexible(child: Text('Back to website')),
            ],
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LabSpace.md),
      child: Tooltip(
        message: 'Back to website',
        child: TextButton(
          style: TextButton.styleFrom(
            foregroundColor: colour,
            padding: const EdgeInsets.all(LabSpace.sm),
          ),
          onPressed: onPressed,
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _icon,
              SizedBox(height: LabSpace.xs),
              Text('Website'),
            ],
          ),
        ),
      ),
    );
  }
}
