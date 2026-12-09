import 'package:flutter/material.dart';

import 'package:my_app/data/coach_chat.dart';
import 'package:my_app/data/workout_store.dart';
import 'package:my_app/logic/coach.dart';
import 'package:my_app/logic/workout_planner.dart';
import 'package:my_app/screens/active_workout_screen.dart';
import 'package:my_app/screens/exercise_overview_screen.dart';
import 'package:my_app/services/api_client.dart';
import 'package:my_app/theme/app_theme.dart';

// Step 1: the user picks a focus, the time and a goal.
class SmartWorkoutScreen extends StatefulWidget {
  const SmartWorkoutScreen({super.key});

  @override
  State<SmartWorkoutScreen> createState() => _SmartWorkoutScreenState();
}

class _SmartWorkoutScreenState extends State<SmartWorkoutScreen> {
  late final List<FocusReadiness> readiness;
  late final WorkoutFocus recommended;
  late WorkoutFocus focus;
  int minutes = 45;
  TrainingGoal goal = TrainingGoal.muscle;

  @override
  void initState() {
    super.initState();
    final statuses = muscleRecovery(WorkoutStore.instance.workouts);
    readiness = workoutFocuses.map((f) => readinessOf(f, statuses)).toList();
    recommended = recommendedFocus(statuses);
    focus = recommended;
  }

  void createPlan() {
    final plan = generatePlan(
      focus: focus,
      minutes: minutes,
      goal: goal,
      history: WorkoutStore.instance.workouts,
    );
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => WorkoutPlanScreen(plan: plan)),
    );
  }

  Widget _question(String number, String text) {
    return Row(
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: AppColors.lime,
          child: Text(
            number,
            style: const TextStyle(color: AppColors.onLime, fontWeight: FontWeight.w900, fontSize: 13),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: AppColors.text, fontSize: 17, fontWeight: FontWeight.w800),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Smart workout')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          const Text(
            'Answer three questions and get a ready plan with sets, reps and weights '
            'based on your history.',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          _question('1', 'What do you want to train?'),
          const SizedBox(height: 12),
          for (final r in readiness)
            _FocusTile(
              readiness: r,
              selected: r.focus == focus,
              recommended: r.focus == recommended,
              onTap: () => setState(() => focus = r.focus),
            ),
          const SizedBox(height: 14),
          _question('2', 'How much time do you have?'),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final m in planDurations)
                ChoiceChip(
                  label: Text('$m min'),
                  selected: minutes == m,
                  onSelected: (_) => setState(() => minutes = m),
                ),
            ],
          ),
          const SizedBox(height: 22),
          _question('3', 'What is your goal?'),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _GoalCard(
                  icon: Icons.fitness_center,
                  title: 'Muscle',
                  subtitle: '8-12 reps, shorter rest',
                  selected: goal == TrainingGoal.muscle,
                  onTap: () => setState(() => goal = TrainingGoal.muscle),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _GoalCard(
                  icon: Icons.bolt,
                  title: 'Strength',
                  subtitle: '5-8 reps, heavier weight',
                  selected: goal == TrainingGoal.strength,
                  onTap: () => setState(() => goal = TrainingGoal.strength),
                ),
              ),
            ],
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: ElevatedButton.icon(
            onPressed: createPlan,
            icon: const Icon(Icons.auto_awesome),
            label: const Text(
              'Create my plan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          ),
        ),
      ),
    );
  }
}

class _FocusTile extends StatelessWidget {
  final FocusReadiness readiness;
  final bool selected;
  final bool recommended;
  final VoidCallback onTap;

  const _FocusTile({
    required this.readiness,
    required this.selected,
    required this.recommended,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final ready = readiness.ready;
    final statusColor = ready ? AppColors.lime : AppColors.warning;
    final status = ready ? 'Ready' : 'Recovering: ${readiness.recovering.join(', ')}';

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: selected ? AppColors.lime.withAlpha(26) : AppColors.card,
        borderRadius: BorderRadius.circular(18),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: selected ? AppColors.lime : AppColors.border),
            ),
            child: Row(
              children: [
                Icon(
                  selected ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: selected ? AppColors.lime : AppColors.muted,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              readiness.focus.name,
                              style: const TextStyle(
                                color: AppColors.text,
                                fontSize: 16,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          if (recommended) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: AppColors.lime,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Text(
                                'Recommended',
                                style: TextStyle(
                                  color: AppColors.onLime,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        readiness.focus.description,
                        style: const TextStyle(color: AppColors.muted, fontSize: 13),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        status,
                        style: TextStyle(color: statusColor, fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  const _GoalCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? AppColors.lime.withAlpha(26) : AppColors.card,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: selected ? AppColors.lime : AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: selected ? AppColors.lime : AppColors.muted),
              const SizedBox(height: 8),
              Text(
                title,
                style: const TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(subtitle, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}

// Step 2: the plan. The user can swap exercises, regenerate,
// ask the AI coach why and start the workout.
class WorkoutPlanScreen extends StatefulWidget {
  final WorkoutPlan plan;

  const WorkoutPlanScreen({super.key, required this.plan});

  @override
  State<WorkoutPlanScreen> createState() => _WorkoutPlanScreenState();
}

class _WorkoutPlanScreenState extends State<WorkoutPlanScreen> {
  late WorkoutPlan plan = widget.plan;
  int seed = 0;

  void regenerate() {
    setState(() {
      seed++;
      plan = generatePlan(
        focus: plan.focus,
        minutes: plan.minutes,
        goal: plan.goal,
        history: WorkoutStore.instance.workouts,
        seed: seed,
      );
    });
  }

  void swap(int index) {
    final next = swapExercise(plan, index, WorkoutStore.instance.workouts);
    if (identical(next, plan)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No other exercise of this kind left')),
      );
      return;
    }
    setState(() => plan = next);
  }

  void start() {
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => ActiveWorkoutScreen(initialName: plan.focus.name, plan: plan.exercises),
      ),
    );
  }

  void explain() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ExplainSheet(prompt: explainPrompt(plan)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final readiness = readinessOf(plan.focus, muscleRecovery(WorkoutStore.instance.workouts));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your plan'),
        actions: [
          IconButton(
            tooltip: 'Regenerate',
            onPressed: regenerate,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: limeCardDecoration(radius: 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  plan.focus.name,
                  style: const TextStyle(color: AppColors.onLime, fontSize: 26, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 2),
                Text(
                  '${goalLabel(plan.goal)} · ${plan.focus.description}',
                  style: TextStyle(color: AppColors.onLime.withAlpha(180)),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    _PlanStat(value: '~${plan.estimatedMinutes}', label: 'minutes'),
                    _PlanStat(value: '${plan.exercises.length}', label: 'exercises'),
                    _PlanStat(value: '${plan.totalSets}', label: 'sets'),
                  ],
                ),
              ],
            ),
          ),
          if (!readiness.ready) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.warning.withAlpha(22),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.warning.withAlpha(110)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.hourglass_bottom, color: AppColors.warning),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      '${readiness.recovering.join(', ')} trained less than 48 hours ago. '
                      'Go lighter today or pick another focus.',
                      style: const TextStyle(color: AppColors.text, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            onPressed: explain,
            icon: const Icon(Icons.auto_awesome, color: AppColors.lime),
            label: const Text('Let AI explain this plan'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
              side: BorderSide(color: AppColors.lime.withAlpha(140)),
            ),
          ),
          const SizedBox(height: 18),
          for (var i = 0; i < plan.exercises.length; i++)
            _PlannedTile(
              number: i + 1,
              exercise: plan.exercises[i],
              onSwap: () => swap(i),
              onInfo: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ExerciseOverviewScreen(
                    exercise: plan.exercises[i].name,
                    showStartButton: false,
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: ElevatedButton.icon(
            onPressed: start,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text(
              'Start workout',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
          ),
        ),
      ),
    );
  }
}

class _PlanStat extends StatelessWidget {
  final String value;
  final String label;

  const _PlanStat({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(color: AppColors.onLime, fontSize: 22, fontWeight: FontWeight.w900),
          ),
          Text(label, style: TextStyle(color: AppColors.onLime.withAlpha(170), fontSize: 12)),
        ],
      ),
    );
  }
}

class _PlannedTile extends StatelessWidget {
  final int number;
  final PlannedExercise exercise;
  final VoidCallback onSwap;
  final VoidCallback onInfo;

  const _PlannedTile({
    required this.number,
    required this.exercise,
    required this.onSwap,
    required this.onInfo,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 15,
            backgroundColor: exercise.main ? AppColors.lime : AppColors.cardHigh,
            child: Text(
              '$number',
              style: TextStyle(
                color: exercise.main ? AppColors.onLime : AppColors.text,
                fontWeight: FontWeight.w800,
                fontSize: 13,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  exercise.name,
                  style: const TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w800),
                ),
                if (exercise.main)
                  const Text(
                    'Main lift',
                    style: TextStyle(color: AppColors.lime, fontSize: 11, fontWeight: FontWeight.w700),
                  ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _Pill('${exercise.sets} × ${exercise.reps}'),
                    _Pill(exercise.weightText),
                    _Pill('Rest ${exercise.restText}'),
                  ],
                ),
                const SizedBox(height: 6),
                Text(exercise.note, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
              ],
            ),
          ),
          Column(
            children: [
              IconButton(
                tooltip: 'Swap exercise',
                onPressed: onSwap,
                icon: const Icon(Icons.swap_horiz, color: AppColors.lime),
              ),
              IconButton(
                tooltip: 'How to do it',
                onPressed: onInfo,
                icon: const Icon(Icons.info_outline, color: AppColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  final String text;

  const _Pill(this.text);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: AppColors.cardHigh,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        text,
        style: const TextStyle(color: AppColors.text, fontSize: 12, fontWeight: FontWeight.w600),
      ),
    );
  }
}

// Asks the AI coach (through our server) why this plan makes sense.
class _ExplainSheet extends StatefulWidget {
  final String prompt;

  const _ExplainSheet({required this.prompt});

  @override
  State<_ExplainSheet> createState() => _ExplainSheetState();
}

class _ExplainSheetState extends State<_ExplainSheet> {
  late Future<String> answer = _ask();

  Future<String> _ask() async {
    final reply = await ApiClient.instance.coachChat(
      [
        {'role': 'user', 'text': widget.prompt},
      ],
      health: CoachConversation.healthProvider?.call(),
    );
    return cleanCoachText(reply);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(Icons.auto_awesome, color: AppColors.lime),
              SizedBox(width: 8),
              Text(
                'Why this plan?',
                style: TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Flexible(
            child: FutureBuilder<String>(
            future: answer,
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const Padding(
                  padding: EdgeInsets.symmetric(vertical: 30),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      error is ApiException ? error.message : 'Something went wrong.',
                      style: const TextStyle(color: AppColors.danger),
                    ),
                    TextButton.icon(
                      onPressed: () => setState(() => answer = _ask()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Try again'),
                    ),
                  ],
                );
              }
              return SingleChildScrollView(
                child: Text(
                  snapshot.data ?? '',
                  style: const TextStyle(color: AppColors.text, fontSize: 15, height: 1.45),
                ),
              );
            },
          ),
          ),
        ],
      ),
    );
  }
}
