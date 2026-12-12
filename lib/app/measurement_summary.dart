import 'package:material_ui/material_ui.dart';
import '../features/live_analysis/analysis_view_source.dart';
import 'analysis_widgets.dart';

/// Snapshot on request: no point-by-point live announcements or focus changes.
class MeasurementSummaryButton extends StatelessWidget {
  const MeasurementSummaryButton({super.key, required this.source});
  final AnalysisViewSource source;
  @override
  Widget build(BuildContext context) => TextButton.icon(
    style: inlineActionStyle(),
    icon: const Icon(Icons.info_outline, size: 18),
    label: const Text('Inspect measurements'),
    onPressed: () {
      final f = source.current;
      final pitch = f?.f0 == null
          ? 'Pitch unavailable.'
          : 'Current pitch: ${f!.f0!.toStringAsFixed(1)} hertz. ${f.signalLabel}.';
      final formants = List.generate(
        3,
        (i) => f?.formants == null
            ? 'Estimated F${i + 1}: unavailable.'
            : 'Estimated F${i + 1}: ${f!.formants![i].toStringAsFixed(0)} hertz.',
      ).join('\n');
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(
                  header: true,
                  namesRoute: true,
                  child: Text(
                    'Measurement snapshot',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  '${source.timelineUs == null
                      ? source.active
                            ? 'Microphone active.'
                            : 'Microphone inactive.'
                      : 'Recorded audio position: ${(source.timelineUs! / 1000000).toStringAsFixed(2)} seconds.'}\n\n$pitch${f == null ? '' : '\nPeriodicity: ${f.periodicity.toStringAsFixed(2)} — uncalibrated reliability statistic.'}\n\n$formants\n\nSpectrogram: frequency magnitudes from 0 to 5,000 hertz. ${f == null ? 'Current spectral measurement unavailable.' : 'Current spectral measurement available.'}\n\nFormants are vowel-related resonance frequencies measured from your voice. Missing values are unavailable. This snapshot stays fixed while you read.',
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    },
  );
}

class MeasurementHelp extends StatelessWidget {
  const MeasurementHelp({super.key});
  @override
  Widget build(BuildContext context) => const ExpansionTile(
    // Its own storage key, so its open/closed state never collides with the
    // scroll position the page remembers.
    key: PageStorageKey('about-these-measurements'),
    title: Text('About these measurements'),
    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 16),
    children: [
      Text(
        'Pitch (F0) describes the vibration rate of voiced sound, in hertz. Formants are estimated frequency bands that change with the vowel; they do not measure gender or overall vocal size. A spectrogram shows sound intensity across frequencies over time. Silence, clipping, noise and uncertain estimates can leave gaps.',
      ),
    ],
  );
}
