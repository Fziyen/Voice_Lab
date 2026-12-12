import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../../app/design_tokens.dart';

const appLegalese = '© 2026 Lena Fziyen · MIT License with Commons Clause';

/// The bundled privacy policy, readable offline inside the app (Google Play
/// requires the policy to be reachable in-app as well as in the listing).
class PrivacyPolicyScreen extends StatelessWidget {
  const PrivacyPolicyScreen({super.key, this.load});

  /// Override for tests; defaults to the bundled asset.
  final Future<String> Function()? load;

  static const asset = 'assets/legal/privacy_policy.md';

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Privacy policy')),
    body: FutureBuilder<String>(
      future: (load ?? () => rootBundle.loadString(asset))(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'The privacy policy could not be loaded. It is also published at github.com/Fziyen/Voice_Lab (docs/PRIVACY_POLICY.md).',
              ),
            ),
          );
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        return SelectionArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: _markdown(context, snapshot.data!),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );

  /// Minimal renderer for the policy's own Markdown: headings, bullets,
  /// paragraphs and **bold** spans.
  static List<Widget> _markdown(BuildContext context, String source) {
    final theme = Theme.of(context);
    final out = <Widget>[];
    for (final raw in source.split('\n')) {
      final line = raw.trimRight();
      if (line.isEmpty) continue;
      if (line.startsWith('# ')) {
        out.add(
          Semantics(
            header: true,
            child: Text(
              line.substring(2),
              style: theme.textTheme.headlineSmall,
            ),
          ),
        );
        out.add(const SizedBox(height: LabSpace.sm));
      } else if (line.startsWith('### ')) {
        out.add(const SizedBox(height: LabSpace.sm));
        out.add(
          Semantics(
            header: true,
            child: Text(line.substring(4), style: theme.textTheme.titleSmall),
          ),
        );
        out.add(const SizedBox(height: LabSpace.xs));
      } else if (line.startsWith('## ')) {
        out.add(const SizedBox(height: LabSpace.lg));
        out.add(
          Semantics(
            header: true,
            child: Text(line.substring(3), style: theme.textTheme.titleMedium),
          ),
        );
        out.add(const SizedBox(height: LabSpace.xs));
      } else if (line.startsWith('- ')) {
        out.add(
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('•  '),
                Expanded(child: _rich(theme, line.substring(2))),
              ],
            ),
          ),
        );
      } else {
        out.add(
          Padding(
            padding: const EdgeInsets.only(bottom: LabSpace.sm),
            child: _rich(theme, line),
          ),
        );
      }
    }
    return out;
  }

  static Widget _rich(ThemeData theme, String text) {
    final parts = text.split('**');
    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium,
        children: [
          for (var i = 0; i < parts.length; i++)
            TextSpan(
              text: parts[i],
              style: i.isOdd
                  ? const TextStyle(fontWeight: FontWeight.w600)
                  : null,
            ),
        ],
      ),
    );
  }
}

/// Installed version (e.g. "1.0.0 (1)") from the platform, so it never goes
/// stale after a release bump.
class AppVersionText extends StatelessWidget {
  const AppVersionText({super.key, this.suffix = ''});
  final String suffix;

  static Future<String> _version() async {
    try {
      final info = await PackageInfo.fromPlatform();
      return 'Version ${info.version} (${info.buildNumber})';
    } catch (_) {
      return 'Version unavailable';
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<String>(
    future: _version(),
    builder: (context, snapshot) =>
        Text('${snapshot.data ?? 'Version …'}$suffix'),
  );
}

void showOpenSourceLicenses(BuildContext context) => showLicensePage(
  context: context,
  applicationName: 'Voice Lab',
  applicationLegalese: appLegalese,
);
