import 'dart:async';
import 'package:flutter/material.dart';
import '../../app/lab_select.dart';
import '../../app/analysis_widgets.dart';
import '../../core/audio/record_audio_capture_service.dart';
import '../../core/audio/local_playback_service.dart';
import 'reference_export_service.dart';
import 'reference_capture_controller.dart';
import 'reference_sample_store.dart';
import 'reference_take.dart';

class ReferenceSamplesScreen extends StatefulWidget {
  const ReferenceSamplesScreen({
    super.key,
    this.controller,
    this.vowel = 'a',
    this.audioConsentAcceptedAt,
  });
  final ReferenceCaptureController? controller;
  final String vowel;
  final DateTime? audioConsentAcceptedAt;
  @override
  State<ReferenceSamplesScreen> createState() => _ReferenceSamplesScreenState();
}

class _ReferenceSamplesScreenState extends State<ReferenceSamplesScreen>
    with WidgetsBindingObserver {
  late final ReferenceCaptureController controller;
  bool _closing = false;
  @override
  void initState() {
    super.initState();
    controller =
        widget.controller ??
        ReferenceCaptureController(
          RecordAudioCaptureService(),
          LocalReferenceSampleStore(),
          initialVowel: widget.vowel,
          audioConsentAcceptedAt: widget.audioConsentAcceptedAt,
          playback: AudioplayersLocalPlayback(),
          exporter: PickerReferenceExport(),
        );
    WidgetsBinding.instance.addObserver(this);
    unawaited(controller.loadSamples());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(controller.discard());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (widget.controller == null) {
      controller.dispose();
    } else {
      unawaited(controller.discard());
    }
    super.dispose();
  }

  Future<void> close() async {
    if (_closing) return;
    _closing = true;
    await controller.discard();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> delete(SavedReferenceSample sample) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this sample?'),
        content: const Text(
          'Deletes the entire sample folder, including its WAV, receipt, draft and any files added there. Copies or reports elsewhere must be deleted separately.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            style: destructiveButtonStyle(context),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (approved == true) await controller.deleteSample(sample.id);
  }

  Future<void> export(SavedReferenceSample sample) async {
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Export a private reference copy?'),
        content: const Text(
          'Creates a ZIP containing your voice, participant/session IDs, microphone/setup details, consent receipt and unreviewed draft. Choose a private local destination. The system picker may offer cloud locations; the app does not upload automatically. Delete exported copies separately. This does not grant permission to redistribute your recording or validate a baseline.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Choose destination'),
          ),
        ],
      ),
    );
    if (approved == true && mounted) {
      await controller.exportSample(sample, privateCopyConfirmed: true);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: false,
    onPopInvokedWithResult: (didPop, result) {
      if (!didPop) unawaited(close());
    },
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Close reference samples',
          icon: const Icon(Icons.arrow_back),
          onPressed: close,
        ),
        title: const Text('Reference samples'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: controller,
          builder: (context, _) => SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 920),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Private vowel references',
                      style: TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Optional recordings for later acoustic validation. Sustain a comfortable /a/, /i/ or /u/ for 3–6 seconds. These samples are unreviewed; they do not establish accuracy or enable Save baseline.',
                    ),
                    const SizedBox(height: 20),
                    LabCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'a', label: Text('/a/')),
                              ButtonSegment(value: 'i', label: Text('/i/')),
                              ButtonSegment(value: 'u', label: Text('/u/')),
                            ],
                            selected: {controller.vowel},
                            onSelectionChanged: controller.busy
                                ? null
                                : (value) => controller.setIdentity(
                                    vowel: value.first,
                                  ),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'Use the same pseudonym for your recordings so a reviewer can keep participants separate. No real name needed.',
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 16,
                            runSpacing: 12,
                            children: [
                              SizedBox(
                                width: 240,
                                child: TextFormField(
                                  initialValue: controller.participant,
                                  enabled: !controller.busy,
                                  decoration: const InputDecoration(
                                    labelText: 'Participant pseudonym',
                                  ),
                                  onChanged: (v) =>
                                      controller.setIdentity(participant: v),
                                ),
                              ),
                              SizedBox(
                                width: 240,
                                child: TextFormField(
                                  initialValue: controller.session,
                                  enabled: !controller.busy,
                                  decoration: const InputDecoration(
                                    labelText: 'Session ID',
                                  ),
                                  onChanged: (v) =>
                                      controller.setIdentity(session: v),
                                ),
                              ),
                            ],
                          ),
                          if (!controller.validIdentity)
                            const Padding(
                              padding: EdgeInsets.only(top: 8),
                              child: Text(
                                'IDs need 1–64 letters, digits, underscores or hyphens.',
                              ),
                            ),
                          const SizedBox(height: 16),
                          const Text(
                            'Record your own vowel, then review it. Only Save sample keeps this reference on your device. No automatic uploads or sharing.',
                          ),
                          const SizedBox(height: 8),
                          _CaptureSetup(controller),
                          const SizedBox(height: 12),
                          Text(
                            controller.message,
                            key: const Key('reference-status'),
                          ),
                          const SizedBox(height: 10),
                          Semantics(
                            label: 'Recording duration',
                            value:
                                '${controller.seconds.toStringAsFixed(1)} seconds of 6',
                            child: LinearProgressIndicator(
                              value: (controller.seconds / 6).clamp(0, 1),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '${controller.seconds.toStringAsFixed(1)} / 6.0 s',
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: controller.canRecord
                                    ? controller.start
                                    : null,
                                icon: const Icon(Icons.mic),
                                label: const Text('Record vowel'),
                              ),
                              OutlinedButton.icon(
                                onPressed: controller.recording
                                    ? controller.stop
                                    : null,
                                icon: const Icon(Icons.stop),
                                label: const Text('Stop take'),
                              ),
                              TextButton(
                                onPressed:
                                    controller.busy || controller.take != null
                                    ? controller.discard
                                    : null,
                                child: const Text('Discard unsaved take'),
                              ),
                            ],
                          ),
                          if (!controller.consent)
                            const Text(
                              'Complete the microphone and local-recording setup before recording.',
                            ),
                        ],
                      ),
                    ),
                    if (controller.take case final ReferenceTake take) ...[
                      const SizedBox(height: 16),
                      LabCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Review unsaved take',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Semantics(
                              label:
                                  'Measured waveform, ${take.seconds.toStringAsFixed(1)} seconds',
                              child: SizedBox(
                                height: 100,
                                width: double.infinity,
                                child: CustomPaint(
                                  painter: _WaveformPainter(
                                    take.summary.peaks,
                                    Theme.of(context).colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              '/${take.vowel}/ • ${take.format.sampleRate} Hz PCM • ${take.format.channels} channel(s)',
                            ),
                            Text(
                              take.format.diagnostics?.inputDescription ??
                                  'Input route unavailable • capture adapter did not report it.',
                            ),
                            Text(
                              'Whole-take level: ${take.summary.rmsDb == null ? 'Silence' : '${take.summary.rmsDb!.toStringAsFixed(1)} dBFS'} • clipped samples: ${(100 * take.summary.clippedFraction).toStringAsFixed(1)}%',
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'Unsaved review stays in memory. Save a sample to listen to it. Level and duration are not formant-quality approval. A reviewer must select stable intervals and compare against Praat.',
                            ),
                            const SizedBox(height: 12),
                            FilledButton.icon(
                              onPressed: controller.canSave
                                  ? controller.save
                                  : null,
                              icon: const Icon(Icons.save_outlined),
                              label: const Text('Save sample'),
                            ),
                            if (take.seconds < 2.2)
                              const Text(
                                'Record at least 2.2 seconds so a reviewer can select a full two-second analysis window.',
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Saved on this device',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Refresh saved samples',
                          onPressed:
                              controller.loadingSamples || controller.busy
                              ? null
                              : controller.loadSamples,
                          icon: const Icon(Icons.refresh),
                        ),
                      ],
                    ),
                    if (controller.storageError != null)
                      Text(controller.storageError!),
                    Text(
                      controller.mediaMessage,
                      key: const Key('reference-media-status'),
                    ),
                    if (controller.loadingSamples)
                      const LinearProgressIndicator(),
                    if (!controller.loadingSamples &&
                        controller.samples.isEmpty)
                      const Text('No saved reference samples.'),
                    for (final sample in controller.samples)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: LabCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      sample.incomplete
                                          ? 'Incomplete sample • delete to remove files'
                                          : '/${sample.vowel}/ • ${sample.seconds.toStringAsFixed(1)} s • Unreviewed',
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete sample ${sample.id}',
                                    onPressed: controller.busy
                                        ? null
                                        : () => delete(sample),
                                    icon: const Icon(Icons.delete_outline),
                                  ),
                                ],
                              ),
                              Text(
                                sample.createdAt,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: 6),
                              SelectableText(
                                sample.directory,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (!sample.incomplete) ...[
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 12,
                                  runSpacing: 8,
                                  children: [
                                    OutlinedButton.icon(
                                      onPressed:
                                          controller.playingId == sample.id
                                          ? controller.stopPlayback
                                          : controller.canPlay(sample)
                                          ? () => controller.playSample(sample)
                                          : null,
                                      icon: Icon(
                                        controller.playingId == sample.id
                                            ? Icons.stop
                                            : Icons.play_arrow,
                                      ),
                                      label: Text(
                                        controller.playingId == sample.id
                                            ? 'Stop playback'
                                            : 'Play saved sample',
                                      ),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: controller.canExport(sample)
                                          ? () => export(sample)
                                          : null,
                                      icon: const Icon(
                                        Icons.file_download_outlined,
                                      ),
                                      label: const Text('Export ZIP'),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 16),
                    const Text(
                      'Playback uses saved WAVs with the microphone off. Export makes a separate private copy only after confirmation and the system Save dialog; cancel there to prevent it. Backgrounding stops playback and discards unsaved takes, but a Save dialog already opened owns its export. Independent review is required before validation. No automatic recording persistence.',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

class _CaptureSetup extends StatelessWidget {
  const _CaptureSetup(this.controller);
  final ReferenceCaptureController controller;
  @override
  Widget build(BuildContext context) => ExpansionTile(
    key: const PageStorageKey('reference-capture-setup'),
    tilePadding: EdgeInsets.zero,
    title: const Text('Capture setup (optional)'),
    childrenPadding: const EdgeInsets.only(bottom: 16),
    expandedCrossAxisAlignment: CrossAxisAlignment.start,
    children: [
      // The text fields inside remember their scroll offsets: keep them
      // under their own key, apart from the tile's open/closed state.
      KeyedSubtree(
        key: const PageStorageKey('reference-capture-setup-fields'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Document the setup for later comparisons. Device selection requests a microphone; actual routing and hardware rate remain unverified. Notes are your description, not measured acoustic quality. Avoid real names.',
            ),
            const SizedBox(height: 12),
            if (controller.inputSelectionSupported) ...[
              OutlinedButton.icon(
                onPressed: controller.canListInputs
                    ? controller.listInputs
                    : null,
                icon: const Icon(Icons.refresh),
                label: Text(
                  controller.listingInputs
                      ? 'Listing microphones…'
                      : 'List microphones',
                ),
              ),
              const Text(
                'List microphones checks system permission. It does not start capture.',
              ),
              const SizedBox(height: 12),
              LabSelect<String>(
                label: 'Requested microphone',
                value: controller.selectedInput?.id ?? '',
                options: [
                  ('', 'System default'),
                  for (final input in controller.inputs)
                    (input.id, input.label),
                  if (controller.selectedInput != null &&
                      !controller.inputs.any(
                        (d) => d.id == controller.selectedInput!.id,
                      ))
                    (
                      controller.selectedInput!.id,
                      '${controller.selectedInput!.label} (not listed)',
                    ),
                ],
                onChanged: controller.canConfigureSetup && controller.consent
                    ? controller.selectInputId
                    : null,
              ),
              const SizedBox(height: 8),
              Text(
                controller.inputMessage,
                key: const Key('reference-input-status'),
              ),
            ] else
              const Text(
                'This adapter uses automatic/system routing. Device selection is unavailable here.',
              ),
            const SizedBox(height: 16),
            TextFormField(
              key: const Key('reference-microphone-note'),
              initialValue: controller.setup.microphone,
              enabled: controller.canConfigureSetup,
              maxLength: 160,
              decoration: const InputDecoration(
                labelText: 'Microphone/setup description',
                hintText: 'Optional • unknown if blank',
              ),
              onChanged: (value) => controller.setSetup(microphone: value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('reference-distance-note'),
              initialValue: controller.setup.distanceCm?.toString() ?? '',
              enabled: controller.canConfigureSetup,
              maxLength: 16,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Approximate mic distance (cm)',
                hintText: 'Optional • your estimate',
              ),
              onChanged: (value) => controller.setSetup(distance: value),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('reference-environment-note'),
              initialValue: controller.setup.environment,
              enabled: controller.canConfigureSetup,
              maxLength: 240,
              decoration: const InputDecoration(
                labelText: 'Environment',
                hintText: 'Optional • e.g. quiet room',
              ),
              onChanged: (value) => controller.setSetup(environment: value),
            ),
            if (controller.setupError != null) Text(controller.setupError!),
            if (controller.take != null)
              const Text(
                'Setup is attached to this take. Save or discard it before editing setup.',
              ),
            const Text(
              'Setup and device details are saved only with Save sample. PCM output rate does not measure the hardware rate.',
            ),
          ],
        ),
      ),
    ],
  );
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(this.peaks, this.color);
  final List<double> peaks;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    for (var i = 0; i < peaks.length; i++) {
      final x = (i + .5) * size.width / peaks.length;
      final amplitude = peaks[i] * size.height * .48;
      canvas.drawLine(
        Offset(x, size.height / 2 - amplitude),
        Offset(x, size.height / 2 + amplitude),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) =>
      peaks != oldDelegate.peaks || color != oldDelegate.color;
}
