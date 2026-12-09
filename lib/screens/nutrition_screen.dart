import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:my_app/data/body_store.dart';
import 'package:my_app/data/nutrition.dart';
import 'package:my_app/logic/workout_stats.dart';
import 'package:my_app/services/api_client.dart';
import 'package:my_app/theme/app_theme.dart';

const Color proteinColor = Color(0xFFFF7A8A);
const Color carbsColor = Color(0xFFFFB547);
const Color fatColor = Color(0xFF9B8CFF);

NutritionTargets? currentTargets() {
  final profile = NutritionStore.instance.profile;
  final weight = latestValue(BodyStore.instance.measurements, 'weightKg');
  if (profile == null || weight == null) return null;
  return calculateTargets(profile, weight);
}

String _time(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

String _grams(double g) => '${g.round()} g';

class NutritionScreen extends StatefulWidget {
  const NutritionScreen({super.key});

  @override
  State<NutritionScreen> createState() => _NutritionScreenState();
}

class _NutritionScreenState extends State<NutritionScreen> {
  final store = NutritionStore.instance;
  DateTime day = DateTime.now();

  bool get isToday => sameDay(day, DateTime.now());

  @override
  void initState() {
    super.initState();
    store.ensureLoaded();
    BodyStore.instance.ensureLoaded();
  }

  void showMessage(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.danger : null),
    );
  }

  // Meals added for another day get a time in the middle of that day.
  DateTime get mealTime {
    final now = DateTime.now();
    return isToday ? now : DateTime(day.year, day.month, day.day, 12);
  }

  Future<void> openProfile() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _ProfileForm(),
    );
  }

  Future<void> addManually() async {
    final meal = await showModalBottomSheet<Meal>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MealForm(time: mealTime),
    );
    if (meal != null) await store.addMeal(meal);
  }

  Future<void> snapMeal() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: AppColors.lime),
              title: const Text('Take a photo of your meal'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: AppColors.lime),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(sheetContext, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: source, maxWidth: 1280, imageQuality: 80);
    } catch (_) {
      if (mounted) showMessage('Could not open the camera or gallery', error: true);
      return;
    }
    if (picked == null || !mounted) return;
    final bytes = await picked.readAsBytes();
    if (!mounted) return;

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(
          children: [
            CircularProgressIndicator(),
            SizedBox(width: 18),
            Expanded(child: Text('AI is looking at your meal...')),
          ],
        ),
      ),
    );

    FoodEstimate? estimate;
    String problem = 'Something went wrong. Please try again.';
    try {
      estimate = await ApiClient.instance.recognizeFood(bytes);
    } on ApiException catch (e) {
      problem = e.message;
    } catch (_) {}
    if (!mounted) return;
    Navigator.of(context, rootNavigator: true).pop();

    if (estimate == null) {
      showMessage(problem, error: true);
      return;
    }
    final meal = await showModalBottomSheet<Meal>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MealForm(time: mealTime, estimate: estimate, photoPath: picked!.path),
    );
    if (meal != null) await store.addMeal(meal);
  }

  Future<void> quickAdd(Meal meal) async {
    await store.addMeal(Meal(
      name: meal.name,
      eatenAt: mealTime,
      kcal: meal.kcal,
      protein: meal.protein,
      carbs: meal.carbs,
      fat: meal.fat,
    ));
    if (mounted) showMessage('${meal.name} added');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nutrition'),
        actions: [
          IconButton(
            tooltip: 'My goal',
            onPressed: openProfile,
            icon: const Icon(Icons.tune),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge([store, BodyStore.instance]),
        builder: (context, _) {
          final targets = currentTargets();
          final totals = totalsOn(store.meals, day);
          final meals = mealsOn(store.meals, day);
          final recent = recentMeals(store.meals);

          return RefreshIndicator(
            onRefresh: store.refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
              children: [
                Row(
                  children: [
                    IconButton(
                      onPressed: () => setState(() => day = day.subtract(const Duration(days: 1))),
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        isToday ? 'Today' : '${shortDate(day)}, ${day.year}',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: AppColors.text,
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: isToday
                          ? null
                          : () => setState(() => day = day.add(const Duration(days: 1))),
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (targets == null)
                  _SetupCard(
                    missingProfile: store.profile == null,
                    onPressed: openProfile,
                  )
                else
                  _SummaryCard(totals: totals, targets: targets),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: snapMeal,
                        icon: const Icon(Icons.auto_awesome),
                        label: const Text('Snap meal (AI)'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: addManually,
                        icon: const Icon(Icons.edit_outlined, color: AppColors.lime),
                        label: const Text('Add manually'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
                if (recent.isNotEmpty) ...[
                  const SizedBox(height: 18),
                  const Text(
                    'Quick add',
                    style: TextStyle(color: AppColors.text, fontSize: 16, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in recent)
                        ActionChip(
                          avatar: const Icon(Icons.add, size: 18, color: AppColors.lime),
                          label: Text('${m.name} · ${m.kcal}'),
                          onPressed: () => quickAdd(m),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  isToday ? "Today's meals" : 'Meals',
                  style: const TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                if (meals.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Text(
                      'No meals yet. Snap a photo and the AI will estimate the calories.',
                      style: TextStyle(color: AppColors.muted),
                    ),
                  )
                else
                  for (final m in meals)
                    _MealTile(meal: m, onDelete: () => store.removeMeal(m)),
                const SizedBox(height: 16),
                const Text(
                  'Calories and targets are estimates, not medical advice.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SetupCard extends StatelessWidget {
  final bool missingProfile;
  final VoidCallback onPressed;

  const _SetupCard({required this.missingProfile, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: limeCardDecoration(radius: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Set your daily goal',
            style: TextStyle(color: AppColors.onLime, fontSize: 22, fontWeight: FontWeight.w900),
          ),
          const SizedBox(height: 4),
          Text(
            missingProfile
                ? 'Tell us your height, age, activity and goal. We calculate your calories and protein.'
                : 'Add your body weight to calculate your calories and protein.',
            style: TextStyle(color: AppColors.onLime.withAlpha(190)),
          ),
          const SizedBox(height: 14),
          ElevatedButton(
            onPressed: onPressed,
            style: ElevatedButton.styleFrom(
              backgroundColor: AppColors.onLime,
              foregroundColor: AppColors.lime,
            ),
            child: const Text('Set up'),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final MacroTotals totals;
  final NutritionTargets targets;

  const _SummaryCard({required this.totals, required this.targets});

  @override
  Widget build(BuildContext context) {
    final left = targets.kcal - totals.kcal;
    final over = left < 0;
    final progress = (totals.kcal / targets.kcal).clamp(0.0, 1.0).toDouble();

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              SizedBox(
                width: 124,
                height: 124,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CircularProgressIndicator(
                      value: progress,
                      strokeWidth: 12,
                      color: over ? AppColors.warning : AppColors.lime,
                      backgroundColor: AppColors.cardHigh,
                    ),
                    Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '${left.abs()}',
                            style: const TextStyle(
                              color: AppColors.text,
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          Text(
                            over ? 'kcal over' : 'kcal left',
                            style: const TextStyle(color: AppColors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Eaten', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    Text(
                      '${totals.kcal} kcal',
                      style: const TextStyle(color: AppColors.text, fontSize: 22, fontWeight: FontWeight.w900),
                    ),
                    const SizedBox(height: 8),
                    const Text('Daily goal', style: TextStyle(color: AppColors.muted, fontSize: 13)),
                    Text(
                      '${targets.kcal} kcal',
                      style: const TextStyle(color: AppColors.lime, fontSize: 18, fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _MacroBar(label: 'Protein', value: totals.protein, target: targets.protein, color: proteinColor),
          _MacroBar(label: 'Carbs', value: totals.carbs, target: targets.carbs, color: carbsColor),
          _MacroBar(label: 'Fat', value: totals.fat, target: targets.fat, color: fatColor),
        ],
      ),
    );
  }
}

class _MacroBar extends StatelessWidget {
  final String label;
  final double value;
  final int target;
  final Color color;

  const _MacroBar({
    required this.label,
    required this.value,
    required this.target,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Row(
            children: [
              Text(label, style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700)),
              const Spacer(),
              Text(
                '${value.round()} / $target g',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
          const SizedBox(height: 5),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: target <= 0 ? 0 : (value / target).clamp(0.0, 1.0).toDouble(),
              minHeight: 8,
              color: color,
              backgroundColor: AppColors.cardHigh,
            ),
          ),
        ],
      ),
    );
  }
}

class _MealTile extends StatelessWidget {
  final Meal meal;
  final VoidCallback onDelete;

  const _MealTile({required this.meal, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          IconBadge(meal.fromAi ? Icons.auto_awesome : Icons.restaurant, size: 40),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  meal.name,
                  style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 2),
                Text(
                  '${_time(meal.eatenAt)} · P ${_grams(meal.protein)} · '
                  'C ${_grams(meal.carbs)} · F ${_grams(meal.fat)}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          Text(
            '${meal.kcal}',
            style: const TextStyle(color: AppColors.lime, fontSize: 17, fontWeight: FontWeight.w900),
          ),
          const Text(' kcal', style: TextStyle(color: AppColors.muted, fontSize: 12)),
          if (!meal.isSynced)
            const Padding(
              padding: EdgeInsets.only(left: 6),
              child: Icon(Icons.cloud_off, size: 16, color: AppColors.warning),
            ),
          IconButton(
            tooltip: 'Delete',
            onPressed: onDelete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
    );
  }
}

// Used for manual meals and to check the AI estimate before saving it.
class _MealForm extends StatefulWidget {
  final DateTime time;
  final FoodEstimate? estimate;
  final String? photoPath;

  const _MealForm({required this.time, this.estimate, this.photoPath});

  @override
  State<_MealForm> createState() => _MealFormState();
}

class _MealFormState extends State<_MealForm> {
  late final name = TextEditingController(text: widget.estimate?.name ?? '');
  late final kcal = TextEditingController(text: _number(widget.estimate?.kcal));
  late final protein = TextEditingController(text: _number(widget.estimate?.protein));
  late final carbs = TextEditingController(text: _number(widget.estimate?.carbs));
  late final fat = TextEditingController(text: _number(widget.estimate?.fat));
  String? error;

  static String _number(num? value) => value == null ? '' : '${value.round()}';

  @override
  void dispose() {
    for (final c in [name, kcal, protein, carbs, fat]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _read(TextEditingController c) {
    final text = c.text.trim().replaceAll(',', '.');
    if (text.isEmpty) return 0;
    return double.tryParse(text);
  }

  void save() {
    final calories = _read(kcal);
    final p = _read(protein);
    final c = _read(carbs);
    final f = _read(fat);
    if (name.text.trim().isEmpty) {
      setState(() => error = 'Enter a name');
      return;
    }
    if (calories == null || p == null || c == null || f == null) {
      setState(() => error = 'Numbers only, please');
      return;
    }
    if (calories <= 0 || calories > 5000 || p > 500 || c > 500 || f > 500) {
      setState(() => error = 'Calories must be between 1 and 5000');
      return;
    }
    Navigator.pop(
      context,
      Meal(
        name: name.text.trim(),
        eatenAt: widget.time,
        kcal: calories.round(),
        protein: p,
        carbs: c,
        fat: f,
        fromAi: widget.estimate != null,
      ),
    );
  }

  Widget _field(TextEditingController c, String label, String unit) => TextField(
        controller: c,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        style: const TextStyle(color: AppColors.text),
        decoration: InputDecoration(labelText: label, suffixText: unit, isDense: true),
      );

  @override
  Widget build(BuildContext context) {
    final estimate = widget.estimate;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              estimate == null ? 'Add a meal' : 'Check the AI estimate',
              style: const TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w800),
            ),
            if (estimate != null) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.photoPath != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.file(
                        File(widget.photoPath!),
                        width: 92,
                        height: 92,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(width: 92, height: 92),
                      ),
                    ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'AI confidence: ${(estimate.confidence * 100).round()}%',
                          style: const TextStyle(color: AppColors.lime, fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        for (final item in estimate.items)
                          Text(
                            '${item.name} · ${item.grams} g · ${item.kcal} kcal',
                            style: const TextStyle(color: AppColors.text, fontSize: 13),
                          ),
                        if (estimate.note.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(estimate.note, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Text(
                'This is an estimate. Change the numbers if you know better.',
                style: TextStyle(color: AppColors.muted, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            TextField(
              controller: name,
              style: const TextStyle(color: AppColors.text),
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Meal', isDense: true),
            ),
            const SizedBox(height: 10),
            _field(kcal, 'Calories', 'kcal'),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: _field(protein, 'Protein', 'g')),
                const SizedBox(width: 8),
                Expanded(child: _field(carbs, 'Carbs', 'g')),
                const SizedBox(width: 8),
                Expanded(child: _field(fat, 'Fat', 'g')),
              ],
            ),
            if (error != null) ...[
              const SizedBox(height: 10),
              Text(error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: save,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              child: const Text('Save meal', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

// Height, birth year, sex, weight, activity and goal.
class _ProfileForm extends StatefulWidget {
  const _ProfileForm();

  @override
  State<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends State<_ProfileForm> {
  final old = NutritionStore.instance.profile;
  final oldWeight = latestValue(BodyStore.instance.measurements, 'weightKg');
  late final height = TextEditingController(text: old == null ? '' : formatKg(old!.heightCm));
  late final birthYear = TextEditingController(text: old == null ? '' : '${old!.birthYear}');
  late final weight = TextEditingController(text: oldWeight == null ? '' : formatKg(oldWeight!));
  late String sex = old?.sex ?? 'male';
  late String activity = old?.activity ?? 'medium';
  late String goal = old?.goal ?? 'maintain';
  String? error;
  bool saving = false;

  @override
  void dispose() {
    height.dispose();
    birthYear.dispose();
    weight.dispose();
    super.dispose();
  }

  Future<void> save() async {
    final h = double.tryParse(height.text.trim().replaceAll(',', '.'));
    final y = int.tryParse(birthYear.text.trim());
    final w = double.tryParse(weight.text.trim().replaceAll(',', '.'));
    final year = DateTime.now().year;
    if (h == null || h < 100 || h > 250) {
      setState(() => error = 'Height: 100-250 cm');
      return;
    }
    if (y == null || y < year - 100 || y > year - 12) {
      setState(() => error = 'Enter a real birth year');
      return;
    }
    if (w == null || w < 20 || w > 400) {
      setState(() => error = 'Weight: 20-400 kg');
      return;
    }
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await NutritionStore.instance.saveProfile(
        NutritionProfile(heightCm: h, birthYear: y, sex: sex, activity: activity, goal: goal),
      );
      // A new weight is saved as a body measurement, so it also shows in Body progress.
      if (w != oldWeight) {
        await BodyStore.instance.addMeasurement(
          BodyMeasurement(date: DateTime.now(), values: {'weightKg': w}),
        );
      }
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        error = e.message;
      });
    }
  }

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 8),
        child: Text(text, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'My goal',
              style: TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w800),
            ),
            _label('Sex'),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'male', label: Text('Male')),
                ButtonSegment(value: 'female', label: Text('Female')),
              ],
              selected: {sex},
              onSelectionChanged: (s) => setState(() => sex = s.first),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: height,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: AppColors.text),
                    decoration: const InputDecoration(labelText: 'Height', suffixText: 'cm', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: weight,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: AppColors.text),
                    decoration: const InputDecoration(labelText: 'Weight', suffixText: 'kg', isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: birthYear,
                    keyboardType: TextInputType.number,
                    style: const TextStyle(color: AppColors.text),
                    decoration: const InputDecoration(labelText: 'Birth year', isDense: true),
                  ),
                ),
              ],
            ),
            _label('Activity'),
            for (final entry in activityLabels.entries)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                onTap: () => setState(() => activity = entry.key),
                leading: Icon(
                  activity == entry.key ? Icons.radio_button_checked : Icons.radio_button_off,
                  color: activity == entry.key ? AppColors.lime : AppColors.muted,
                ),
                title: Text(entry.value, style: const TextStyle(color: AppColors.text)),
              ),
            _label('Goal'),
            SegmentedButton<String>(
              segments: [
                for (final entry in goalLabels.entries)
                  ButtonSegment(value: entry.key, label: Text(entry.value)),
              ],
              selected: {goal},
              onSelectionChanged: (s) => setState(() => goal = s.first),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(error!, style: const TextStyle(color: AppColors.danger)),
            ],
            const SizedBox(height: 18),
            ElevatedButton(
              onPressed: saving ? null : save,
              style: ElevatedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              child: Text(saving ? 'Saving...' : 'Save', style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

// Small card on the Home screen.
class NutritionHomeCard extends StatefulWidget {
  const NutritionHomeCard({super.key});

  @override
  State<NutritionHomeCard> createState() => _NutritionHomeCardState();
}

class _NutritionHomeCardState extends State<NutritionHomeCard> {
  @override
  void initState() {
    super.initState();
    NutritionStore.instance.ensureLoaded();
    BodyStore.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([NutritionStore.instance, BodyStore.instance]),
      builder: (context, _) {
        final targets = currentTargets();
        final totals = totalsOn(NutritionStore.instance.meals, DateTime.now());
        final progress = targets == null
            ? 0.0
            : (totals.kcal / targets.kcal).clamp(0.0, 1.0).toDouble();

        return Material(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(24),
          child: InkWell(
            borderRadius: BorderRadius.circular(24),
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NutritionScreen()),
            ),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.restaurant, color: AppColors.lime),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Nutrition today',
                          style: TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        targets == null ? 'Set goal' : '${totals.kcal} / ${targets.kcal} kcal',
                        style: const TextStyle(color: AppColors.lime, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 10,
                      color: AppColors.lime,
                      backgroundColor: AppColors.cardHigh,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    targets == null
                        ? 'Snap a photo of your meal, the AI estimates the calories.'
                        : 'Protein ${totals.protein.round()}/${targets.protein} g · '
                            'Carbs ${totals.carbs.round()}/${targets.carbs} g · '
                            'Fat ${totals.fat.round()}/${targets.fat} g',
                    style: const TextStyle(color: AppColors.muted, fontSize: 13),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
