import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:twince_alarm/models/alarm_item.dart';
import 'package:twince_alarm/services/alarm_bridge.dart';
import 'package:twince_alarm/theme/twince_theme.dart';
import 'package:twince_alarm/widgets/sound_picker.dart';

class BulkEditAlarmScreen extends StatefulWidget {
  const BulkEditAlarmScreen({
    super.key,
    required this.planName,
    required this.alarmIds,
  });

  final String planName;
  final Set<int> alarmIds;

  @override
  State<BulkEditAlarmScreen> createState() => _BulkEditAlarmScreenState();
}

class _BulkEditAlarmScreenState extends State<BulkEditAlarmScreen> {
  final _bridge = AlarmBridge.instance;
  AlarmSound? _sound;
  bool _changeDays = false;
  final Set<int> _days = {};
  bool? _enabled;
  bool _saving = false;

  Future<void> _pickSound() async {
    try {
      final sounds = await _bridge.listSounds();
      if (!mounted) return;
      await SoundPicker.open(
        context: context,
        sounds: sounds,
        selectedUri: _sound?.uri ?? '\u0000',
        onSelected: (sound) => setState(() => _sound = sound),
      );
    } on PlatformException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.message ?? 'Could not load sounds')),
        );
      }
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_changeDays && _days.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Select at least one repeat day, or leave repeat days unchanged.',
          ),
        ),
      );
      return;
    }
    if (_sound == null && !_changeDays && _enabled == null) {
      Navigator.pop(context);
      return;
    }
    setState(() => _saving = true);
    var count = 0;
    var scheduleError = false;
    try {
      final alarms = await _bridge.getAlarms();
      for (final alarm in alarms.where(
        (item) => widget.alarmIds.contains(item.id),
      )) {
        final saved = await _bridge.upsert(
          alarm.copyWith(
            soundUri: _sound?.uri,
            repeatDays: _changeDays ? (_days.toList()..sort()) : null,
            enabled: _enabled,
          ),
          preserveSnooze: true,
        );
        count++;
        scheduleError = scheduleError || saved.scheduleError.isNotEmpty;
      }
      if (!mounted) return;
      if (scheduleError) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Saved. Allow exact alarms so they can fire on time.',
            ),
          ),
        );
      }
      Navigator.pop(context, true);
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${error.message ?? 'Could not save alarms'}. $count alarms updated.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    const days = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    return Scaffold(
      appBar: AppBar(title: Text('Edit all · ${widget.planName}')),
      body: TwinceBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text('Only selected settings will change.'),
              ListTile(
                title: const Text('Sound'),
                subtitle: Text(_sound?.name ?? 'Mixed / Leave unchanged'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _saving ? null : _pickSound,
              ),
              CheckboxListTile(
                title: const Text('Change repeat days'),
                subtitle: Text(
                  _changeDays
                      ? (_days.isEmpty
                            ? 'Select repeat days'
                            : repeatLabel(_days.toList()..sort()))
                      : 'Mixed / Leave unchanged',
                ),
                value: _changeDays,
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _changeDays = value == true),
              ),
              if (_changeDays)
                Wrap(
                  spacing: 6,
                  children: [
                    for (var index = 0; index < days.length; index++)
                      FilterChip(
                        label: Text(days[index]),
                        selected: _days.contains(index + 1),
                        onSelected: _saving
                            ? null
                            : (selected) => setState(() {
                                if (selected) {
                                  _days.add(index + 1);
                                } else {
                                  _days.remove(index + 1);
                                }
                              }),
                      ),
                  ],
                ),
              DropdownButtonFormField<bool?>(
                initialValue: _enabled,
                decoration: const InputDecoration(labelText: 'Enabled state'),
                items: const [
                  DropdownMenuItem<bool?>(
                    value: null,
                    child: Text('Mixed / Leave unchanged'),
                  ),
                  DropdownMenuItem<bool?>(value: true, child: Text('Enabled')),
                  DropdownMenuItem<bool?>(
                    value: false,
                    child: Text('Disabled'),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (value) => setState(() => _enabled = value),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: const Text('Save changes'),
              ),
              TextButton(
                onPressed: _saving ? null : () => Navigator.pop(context),
                child: const Text('Cancel'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
