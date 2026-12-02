import 'package:attendance/features/dev_tools/location_probe/cubit/location_probe_cubit.dart';
import 'package:attendance/features/dev_tools/location_probe/model/probe_sample.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

/// Debug-only measurement screen. Deliberately dull: no design work, no
/// navigation into the app, no dependence on an employee account or any
/// Firebase service.
///
/// It is unreachable in a release build (see [LocationProbeGate]); in a debug
/// build it is opened with `--dart-define=ATT_PROBE_BOOT=true`.
class LocationProbeView extends StatefulWidget {
  const LocationProbeView({super.key, this.cubit});

  /// Test seam. Production passes nothing.
  final LocationProbeCubit? cubit;

  @override
  State<LocationProbeView> createState() => _LocationProbeViewState();
}

class _LocationProbeViewState extends State<LocationProbeView>
    with WidgetsBindingObserver {
  late final LocationProbeCubit _cubit;
  late final bool _ownsCubit;

  final _latCtrl = TextEditingController();
  final _lngCtrl = TextEditingController();
  String? _inputError;
  String? _copyMessage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsCubit = widget.cubit == null;
    _cubit = widget.cubit ?? LocationProbeCubit();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsCubit) _cubit.close();
    _latCtrl.dispose();
    _lngCtrl.dispose();
    super.dispose();
  }

  /// Foreground only: a probe run never continues while the app is hidden.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _cubit.state.isRunning) {
      _cubit.stop(reason: ProbeStopReason.background);
    }
  }

  Future<void> _start() async {
    final latText = _latCtrl.text.trim();
    final lngText = _lngCtrl.text.trim();

    setState(() {
      _inputError = null;
      _copyMessage = null;
    });

    if (latText.isEmpty && lngText.isEmpty) {
      _cubit.clearReference();
    } else if (latText.isNotEmpty && lngText.isNotEmpty) {
      final latitude = double.tryParse(latText);
      final longitude = double.tryParse(lngText);
      if (latitude == null || longitude == null) {
        setState(() => _inputError = 'Reference point must be two numbers.');
        return;
      }
      try {
        _cubit.configureReference(
          latitude: latitude,
          longitude: longitude,
        );
      } on ArgumentError {
        setState(() => _inputError = 'Reference point is out of range.');
        return;
      }
      // Nothing echoes the coordinates back; clear the fields so they are not
      // sitting on screen next to a screenshot of the results.
      _latCtrl.clear();
      _lngCtrl.clear();
    } else {
      setState(
        () => _inputError = 'Enter both reference values, or neither.',
      );
      return;
    }

    await _cubit.start();
  }

  Future<void> _copy(String text, String label) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copyMessage = '$label copied. Paste it into the capture.');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Location Probe')),
      body: BlocProvider<LocationProbeCubit>.value(
        value: _cubit,
        child: BlocBuilder<LocationProbeCubit, LocationProbeState>(
          builder: (context, state) {
            final csv = state.isRunning || !state.hasSamples
                ? null
                : _cubit.exportCsv();
            final json = state.isRunning || !state.hasSamples
                ? null
                : _cubit.exportJson();
            return SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _Banner(
                    icon: Icons.science_outlined,
                    color: scheme.error,
                    text:
                        'Debug measurement tool. No coordinates are stored or '
                        'exported; only a distance in metres. Never shipped in '
                        'Release.',
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: [
                        Text(
                          'One run: max ${state.maxReadings} readings, '
                          '${state.windowSeconds}s, foreground only. Each '
                          'reading asks the platform for a fresh fix.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Reference point (optional)',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Typed locally to compute errorMeters on this '
                          'device. The values are cleared on start and never '
                          'saved.',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _latCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      signed: true,
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Latitude',
                                  isDense: true,
                                ),
                                enabled: !state.isRunning,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextField(
                                controller: _lngCtrl,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                      signed: true,
                                      decimal: true,
                                    ),
                                decoration: const InputDecoration(
                                  labelText: 'Longitude',
                                  isDense: true,
                                ),
                                enabled: !state.isRunning,
                              ),
                            ),
                          ],
                        ),
                        if (_inputError != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            _inputError!,
                            style: TextStyle(color: scheme.error, fontSize: 12),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Text(
                              'Environment',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                            const SizedBox(width: 12),
                            DropdownButton<ProbeEnvironment>(
                              value: state.environment,
                              onChanged: state.isRunning
                                  ? null
                                  : (value) {
                                      if (value != null) {
                                        _cubit.setEnvironment(value);
                                      }
                                    },
                              items: const [
                                DropdownMenuItem(
                                  value: ProbeEnvironment.indoors,
                                  child: Text('indoors'),
                                ),
                                DropdownMenuItem(
                                  value: ProbeEnvironment.outdoors,
                                  child: Text('outdoors'),
                                ),
                                DropdownMenuItem(
                                  value: ProbeEnvironment.urban,
                                  child: Text('urban'),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: state.isRunning ? null : _start,
                              icon: const Icon(Icons.play_arrow_rounded),
                              label: const Text('Start measurement'),
                            ),
                            const SizedBox(width: 12),
                            OutlinedButton(
                              onPressed: state.isRunning ? _cubit.stop : null,
                              child: const Text('Stop'),
                            ),
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: state.isRunning ? null : _cubit.reset,
                              child: const Text('Reset'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _StatusLine(state: state),
                        const SizedBox(height: 16),
                        if (state.samples.isEmpty)
                          Text(
                            'No readings yet.',
                            style: Theme.of(context).textTheme.bodySmall,
                          )
                        else
                          for (var i = 0; i < state.samples.length; i++)
                            _SampleRow(index: i + 1, sample: state.samples[i]),
                        if (state.hasSamples && !state.isRunning) ...[
                          const SizedBox(height: 20),
                          Row(
                            children: [
                              OutlinedButton.icon(
                                onPressed: csv == null
                                    ? null
                                    : () => _copy(csv, 'CSV'),
                                icon: const Icon(Icons.copy_all_outlined),
                                label: const Text('Copy CSV'),
                              ),
                              const SizedBox(width: 12),
                              OutlinedButton.icon(
                                onPressed: json == null
                                    ? null
                                    : () => _copy(json, 'JSON'),
                                icon: const Icon(Icons.data_object_rounded),
                                label: const Text('Copy JSON'),
                              ),
                            ],
                          ),
                          if (_copyMessage != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              _copyMessage!,
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: TextStyle(color: color, fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _StatusLine extends StatelessWidget {
  const _StatusLine({required this.state});

  final LocationProbeState state;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final text = switch (state.status) {
      LocationProbeStatus.idle => 'idle',
      LocationProbeStatus.running =>
        'running — ${state.samples.length}/${state.maxReadings} readings',
      LocationProbeStatus.finished =>
        'finished (${state.stopReason.name}) — '
            '${state.samples.length} readings',
    };
    final hint = switch (state.stopReason) {
      ProbeStopReason.permissionDenied =>
        'Location permission was refused. Grant it in system settings, then '
            'start again.',
      ProbeStopReason.servicesDisabled =>
        'Location services are off. Switch them on and start again.',
      ProbeStopReason.background => 'Stopped because the app left the '
          'foreground. The probe never reads in the background.',
      _ => null,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Status: $text',
          style: TextStyle(
            fontFamily: 'monospace',
            fontWeight: FontWeight.w600,
            color: state.isRunning ? scheme.primary : null,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          'Session ${state.sessionId} · platform ${state.platform}'
          '${state.platformVersion.isEmpty ? '' : ' ${state.platformVersion}'}'
          ' · reference ${state.referenceConfigured ? 'set' : 'not set'}',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        if (hint != null) ...[
          const SizedBox(height: 6),
          Text(hint, style: TextStyle(color: scheme.error, fontSize: 12)),
        ],
      ],
    );
  }
}

class _SampleRow extends StatelessWidget {
  const _SampleRow({required this.index, required this.sample});

  final int index;
  final ProbeSample sample;

  String _num(double? value, {String unit = ''}) =>
      value == null ? '—' : '${value.toStringAsFixed(1)}$unit';

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final failed = sample.outcome != ProbeOutcome.success;
    final mock = switch (sample.mockSignal) {
      true => 'mock=YES',
      false => 'mock=no',
      null => 'mock=—',
    };
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: failed
            ? scheme.errorContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '#$index  ${sample.outcome.name}  '
            'acc ${_num(sample.accuracyM, unit: ' m')}  '
            'age ${_num(sample.fixAgeS, unit: ' s')}  '
            'ttf ${_num(sample.timeToFixS, unit: ' s')}  '
            'error ${_num(sample.errorMeters, unit: ' m')}',
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
          const SizedBox(height: 2),
          Text(
            '${sample.permission.name} · $mock'
            '${sample.note == null ? '' : ' · ${sample.note}'}',
            style: TextStyle(
              fontSize: 11,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
