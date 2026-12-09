import 'package:flutter/material.dart';

import 'package:my_app/data/workout_store.dart';
import 'package:my_app/logic/workout_stats.dart';
import 'package:my_app/screens/active_workout_screen.dart';
import 'package:my_app/theme/app_theme.dart';

// One saved workout: its numbers, exercises and records. Can be edited or deleted.
class WorkoutDetailScreen extends StatelessWidget {
  final Workout workout;

  const WorkoutDetailScreen({super.key, required this.workout});

  // The workout may change while this screen is open (edit, sync).
  Workout _current() {
    for (final w in WorkoutStore.instance.workouts) {
      if (w.id == workout.id) return w;
    }
    return workout;
  }

  Future<void> _edit(BuildContext context) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ActiveWorkoutScreen(editWorkout: _current())),
    );
  }

  Future<void> _delete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete workout?'),
        content: Text('"${_current().name}" will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    WorkoutStore.instance.removeWorkout(_current().id);
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: WorkoutStore.instance,
      builder: (context, _) {
        final w = _current();
        final records = personalRecords(WorkoutStore.instance.workouts);

        return Scaffold(
          appBar: AppBar(
            title: Text(w.name),
            actions: [
              IconButton(
                tooltip: 'Edit',
                onPressed: () => _edit(context),
                icon: const Icon(Icons.edit_outlined),
              ),
              IconButton(
                tooltip: 'Delete',
                onPressed: () => _delete(context),
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Row(
                children: [
                  const Icon(Icons.calendar_month, size: 18, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Text(w.formattedDate, style: const TextStyle(color: AppColors.muted)),
                  if (!w.isSynced) ...[
                    const SizedBox(width: 10),
                    const Icon(Icons.cloud_off, size: 16, color: AppColors.warning),
                  ],
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _InfoTile(
                      icon: Icons.timer_outlined,
                      label: 'Duration',
                      value: w.hasDuration ? w.formattedDuration : '-',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _InfoTile(
                      icon: Icons.list_alt,
                      label: 'Exercises',
                      value: '${w.exercises.length}',
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _InfoTile(icon: Icons.bolt, label: 'Volume', value: w.formattedVolume),
                  ),
                ],
              ),
              const SizedBox(height: 22),
              const Text(
                'Exercises',
                style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < w.exercises.length; i++)
                _ExerciseRow(
                  number: i + 1,
                  exercise: w.exercises[i],
                  record: isPersonalRecord(records, w.exercises[i]),
                ),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () => _edit(context),
                icon: const Icon(Icons.edit_outlined, color: AppColors.lime),
                label: const Text('Edit workout'),
                style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _InfoTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;

  const _InfoTile({required this.icon, required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, color: AppColors.lime),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              style: const TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w800),
            ),
          ),
          Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 11)),
        ],
      ),
    );
  }
}

class _ExerciseRow extends StatelessWidget {
  final int number;
  final Exercise exercise;
  final bool record;

  const _ExerciseRow({required this.number, required this.exercise, required this.record});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: record ? AppColors.gold.withAlpha(140) : AppColors.border),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: AppColors.lime,
            child: Text(
              '$number',
              style: const TextStyle(color: AppColors.onLime, fontWeight: FontWeight.w800, fontSize: 13),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.name,
                  style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
                ),
                Text(
                  '${exercise.sets} sets × ${exercise.reps} reps · ${exercise.weight} kg',
                  style: const TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
          if (record)
            const Tooltip(
              message: 'Personal record',
              child: Icon(Icons.emoji_events, color: AppColors.gold),
            ),
        ],
      ),
    );
  }
}
