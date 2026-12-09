import 'dart:io';
import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'package:my_app/data/body_store.dart';
import 'package:my_app/logic/workout_stats.dart';
import 'package:my_app/theme/app_theme.dart';

// Body measurements with a chart, and progress photos with a
// before/after comparison.
class BodyProgressScreen extends StatefulWidget {
  const BodyProgressScreen({super.key});

  @override
  State<BodyProgressScreen> createState() => _BodyProgressScreenState();
}

class _BodyProgressScreenState extends State<BodyProgressScreen> {
  final store = BodyStore.instance;
  String chartField = 'weightKg';

  @override
  void initState() {
    super.initState();
    store.load();
  }

  void showMessage(String text, {bool error = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text), backgroundColor: error ? AppColors.danger : null),
    );
  }

  Future<void> addMeasurement() async {
    final measurement = await showModalBottomSheet<BodyMeasurement>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MeasurementForm(latest: store.measurements),
    );
    if (measurement == null) return;
    await store.addMeasurement(measurement);
    if (mounted) showMessage('Measurement saved');
  }

  Future<void> addPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: AppColors.lime),
              title: const Text('Take a photo'),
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
      picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, imageQuality: 85);
    } catch (_) {
      if (mounted) showMessage('Could not open the camera or gallery', error: true);
      return;
    }
    if (picked == null || !mounted) return;

    // An old photo can be the "before" picture, so ask for the date.
    final now = DateTime.now();
    final date = await showDatePicker(
      context: context,
      helpText: 'When was this photo taken?',
      initialDate: now,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (date == null) return;

    try {
      await store.addPhoto(picked.path, date);
      if (mounted) showMessage('Photo added');
    } catch (_) {
      if (mounted) showMessage('Could not save the photo', error: true);
    }
  }

  void openCompare() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _CompareScreen(photos: store.photos)),
    );
  }

  Widget _sectionTitle(IconData icon, String text) {
    return Row(
      children: [
        Icon(icon, color: AppColors.lime),
        const SizedBox(width: 8),
        Text(
          text,
          style: const TextStyle(color: AppColors.text, fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Body progress')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: addMeasurement,
        backgroundColor: AppColors.lime,
        foregroundColor: AppColors.onLime,
        icon: const Icon(Icons.add),
        label: const Text('Measure', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final measurements = store.measurements;
          final withData = bodyFields.where((f) => latestValue(measurements, f.key) != null).toList();
          if (withData.isNotEmpty && !withData.any((f) => f.key == chartField)) {
            chartField = withData.first.key;
          }

          return RefreshIndicator(
            onRefresh: store.refresh,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
              children: [
                if (store.error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(store.error!, style: const TextStyle(color: AppColors.warning, fontSize: 12)),
                  ),
                _sectionTitle(Icons.straighten, 'Measurements'),
                const SizedBox(height: 12),
                if (measurements.isEmpty)
                  _EmptyCard(
                    icon: Icons.straighten,
                    text: 'Measure your arm, waist or weight once a week and see how they change.',
                    button: 'Add first measurement',
                    onPressed: addMeasurement,
                  )
                else ...[
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.55,
                    children: [
                      for (final f in withData)
                        _MeasureTile(
                          field: f,
                          value: latestValue(measurements, f.key)!,
                          change: changeFor(measurements, f.key),
                          selected: f.key == chartField,
                          onTap: () => setState(() => chartField = f.key),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  _ChartCard(field: bodyField(chartField), points: seriesFor(measurements, chartField)),
                  const SizedBox(height: 14),
                  _HistoryCard(
                    measurements: measurements,
                    onDelete: (m) => store.removeMeasurement(m),
                  ),
                ],
                const SizedBox(height: 26),
                _sectionTitle(Icons.photo_camera_outlined, 'Progress photos'),
                const SizedBox(height: 4),
                const Text(
                  'Photos stay only on this phone. They are never uploaded.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: addPhoto,
                        icon: const Icon(Icons.add_a_photo_outlined, color: AppColors.lime),
                        label: const Text('Add photo'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: store.photos.length >= 2 ? openCompare : null,
                        icon: const Icon(Icons.compare),
                        label: const Text('Before / After'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (store.photos.isEmpty)
                  const Text(
                    'Add a photo today and another one in a few weeks to compare them.',
                    style: TextStyle(color: AppColors.muted),
                  )
                else
                  SizedBox(
                    height: 170,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: store.photos.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final photo = store.photos[index];
                        return _PhotoThumb(
                          photo: photo,
                          onTap: () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => _PhotoScreen(photo: photo)),
                          ),
                        );
                      },
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

String _dateLabel(DateTime d) => '${shortDate(d)}, ${d.year}';

class _EmptyCard extends StatelessWidget {
  final IconData icon;
  final String text;
  final String button;
  final VoidCallback onPressed;

  const _EmptyCard({
    required this.icon,
    required this.text,
    required this.button,
    required this.onPressed,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          IconBadge(icon, size: 48),
          const SizedBox(height: 12),
          Text(text, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 12),
          ElevatedButton(onPressed: onPressed, child: Text(button)),
        ],
      ),
    );
  }
}

class _MeasureTile extends StatelessWidget {
  final BodyField field;
  final double value;
  final double? change;
  final bool selected;
  final VoidCallback onTap;

  const _MeasureTile({
    required this.field,
    required this.value,
    required this.change,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = change;
    final changeText = c == null || c == 0
        ? 'No change yet'
        : '${c > 0 ? '+' : ''}${formatKg(c)} ${field.unit} since start';

    return Material(
      color: selected ? AppColors.lime.withAlpha(26) : AppColors.card,
      borderRadius: BorderRadius.circular(20),
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: selected ? AppColors.lime : AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(field.icon, size: 18, color: AppColors.lime),
                  const SizedBox(width: 6),
                  Text(field.label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
                ],
              ),
              const Spacer(),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '${formatKg(value)} ${field.unit}',
                  style: const TextStyle(color: AppColors.text, fontSize: 22, fontWeight: FontWeight.w900),
                ),
              ),
              Text(
                changeText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c == null || c == 0 ? AppColors.muted : AppColors.lime,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ChartCard extends StatelessWidget {
  final BodyField field;
  final List<(DateTime, double)> points;

  const _ChartCard({required this.field, required this.points});

  @override
  Widget build(BuildContext context) {
    Widget chart;
    if (points.length < 2) {
      chart = const Padding(
        padding: EdgeInsets.symmetric(vertical: 24),
        child: Text(
          'Add one more measurement to see the trend.',
          style: TextStyle(color: AppColors.muted),
        ),
      );
    } else {
      final values = points.map((p) => p.$2).toList();
      final low = values.reduce((a, b) => math.min(a, b));
      final high = values.reduce((a, b) => math.max(a, b));
      final minY = (low - 2).floorToDouble();
      final maxY = (high + 2).ceilToDouble();
      final step = math.max(1, (points.length / 4).ceil());
      chart = SizedBox(
        height: 190,
        child: LineChart(
          LineChartData(
            minX: 0,
            maxX: (points.length - 1).toDouble(),
            minY: minY,
            maxY: maxY,
            borderData: FlBorderData(show: false),
            gridData: FlGridData(
              drawVerticalLine: false,
              getDrawingHorizontalLine: (_) => const FlLine(color: AppColors.border, strokeWidth: 1),
            ),
            lineTouchData: LineTouchData(
              touchTooltipData: LineTouchTooltipData(
                getTooltipColor: (_) => AppColors.cardHigh,
                getTooltipItems: (spots) => spots
                    .map((s) => LineTooltipItem(
                          '${formatKg(s.y)} ${field.unit}',
                          const TextStyle(color: AppColors.lime, fontWeight: FontWeight.w800),
                        ))
                    .toList(),
              ),
            ),
            titlesData: FlTitlesData(
              topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
              leftTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 36,
                  getTitlesWidget: (value, meta) => Text(
                    value.toStringAsFixed(0),
                    style: const TextStyle(color: AppColors.muted, fontSize: 10),
                  ),
                ),
              ),
              bottomTitles: AxisTitles(
                sideTitles: SideTitles(
                  showTitles: true,
                  reservedSize: 26,
                  interval: 1,
                  getTitlesWidget: (value, meta) {
                    final i = value.round();
                    if ((value - i).abs() > 0.01 || i < 0 || i >= points.length || i % step != 0) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        shortDate(points[i].$1),
                        style: const TextStyle(color: AppColors.muted, fontSize: 10),
                      ),
                    );
                  },
                ),
              ),
            ),
            lineBarsData: [
              LineChartBarData(
                spots: [
                  for (var i = 0; i < points.length; i++) FlSpot(i.toDouble(), points[i].$2),
                ],
                isCurved: true,
                preventCurveOverShooting: true,
                color: AppColors.lime,
                barWidth: 3,
                dotData: FlDotData(show: true),
                belowBarData: BarAreaData(
                  show: true,
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [AppColors.lime.withAlpha(70), AppColors.lime.withAlpha(0)],
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 18, 10),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 6, bottom: 12),
            child: Text(
              '${field.label} over time (${field.unit})',
              style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
            ),
          ),
          chart,
        ],
      ),
    );
  }
}

class _HistoryCard extends StatelessWidget {
  final List<BodyMeasurement> measurements;
  final ValueChanged<BodyMeasurement> onDelete;

  const _HistoryCard({required this.measurements, required this.onDelete});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.border),
      ),
      child: ExpansionTile(
        shape: const Border(),
        collapsedShape: const Border(),
        leading: const Icon(Icons.history, color: AppColors.lime),
        title: Text(
          'History (${measurements.length})',
          style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
        ),
        children: [
          for (final m in measurements)
            ListTile(
              dense: true,
              title: Text(
                _dateLabel(m.date),
                style: const TextStyle(color: AppColors.text, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                bodyFields
                    .where((f) => m.values[f.key] != null)
                    .map((f) => '${f.label} ${formatKg(m.values[f.key]!)} ${f.unit}')
                    .join(' · '),
                style: const TextStyle(color: AppColors.muted),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!m.isSynced) const Icon(Icons.cloud_off, size: 16, color: AppColors.warning),
                  IconButton(
                    tooltip: 'Delete',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => onDelete(m),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// Bottom sheet: date + the sizes the user wants to enter.
class _MeasurementForm extends StatefulWidget {
  final List<BodyMeasurement> latest;

  const _MeasurementForm({required this.latest});

  @override
  State<_MeasurementForm> createState() => _MeasurementFormState();
}

class _MeasurementFormState extends State<_MeasurementForm> {
  final controllers = {for (final f in bodyFields) f.key: TextEditingController()};
  DateTime date = DateTime.now();
  String? error;

  @override
  void dispose() {
    for (final c in controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
    );
    if (picked != null) setState(() => date = picked);
  }

  void save() {
    final values = <String, double>{};
    for (final f in bodyFields) {
      final text = controllers[f.key]!.text.trim().replaceAll(',', '.');
      if (text.isEmpty) continue;
      final value = double.tryParse(text);
      if (value == null) {
        setState(() => error = '${f.label} is not a number');
        return;
      }
      final problem = validateBodyValue(f, value);
      if (problem != null) {
        setState(() => error = problem);
        return;
      }
      values[f.key] = value;
    }
    if (values.isEmpty) {
      setState(() => error = 'Enter at least one value');
      return;
    }
    Navigator.pop(context, BodyMeasurement(date: date, values: values));
  }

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
              'New measurement',
              style: TextStyle(color: AppColors.text, fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            const Text(
              'Fill in only what you measured.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: pickDate,
              icon: const Icon(Icons.calendar_month, color: AppColors.lime),
              label: Text(_dateLabel(date)),
            ),
            const SizedBox(height: 14),
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 2.6,
              children: [
                for (final f in bodyFields)
                  TextField(
                    controller: controllers[f.key],
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    style: const TextStyle(color: AppColors.text),
                    decoration: InputDecoration(
                      labelText: f.label,
                      suffixText: f.unit,
                      hintText: latestValue(widget.latest, f.key) == null
                          ? null
                          : formatKg(latestValue(widget.latest, f.key)!),
                      isDense: true,
                    ),
                  ),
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
              child: const Text('Save', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}

Widget _photoImage(ProgressPhoto photo, {BoxFit fit = BoxFit.cover}) {
  return Image.file(
    File(photo.path),
    fit: fit,
    errorBuilder: (_, _, _) => Container(
      color: AppColors.cardHigh,
      alignment: Alignment.center,
      child: const Icon(Icons.broken_image_outlined, color: AppColors.muted),
    ),
  );
}

class _PhotoThumb extends StatelessWidget {
  final ProgressPhoto photo;
  final VoidCallback onTap;

  const _PhotoThumb({required this.photo, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 120,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _photoImage(photo),
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  color: Colors.black54,
                  child: Text(
                    shortDate(photo.date),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PhotoScreen extends StatelessWidget {
  final ProgressPhoto photo;

  const _PhotoScreen({required this.photo});

  Future<void> confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete photo?'),
        content: const Text('The photo will be removed from this phone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    await BodyStore.instance.removePhoto(photo);
    if (context.mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        title: Text(_dateLabel(photo.date)),
        actions: [
          IconButton(
            tooltip: 'Delete',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => confirmDelete(context),
          ),
        ],
      ),
      body: Center(
        child: InteractiveViewer(child: _photoImage(photo, fit: BoxFit.contain)),
      ),
    );
  }
}

class _CompareScreen extends StatefulWidget {
  final List<ProgressPhoto> photos; // oldest first

  const _CompareScreen({required this.photos});

  @override
  State<_CompareScreen> createState() => _CompareScreenState();
}

class _CompareScreenState extends State<_CompareScreen> {
  late ProgressPhoto before = widget.photos.first;
  late ProgressPhoto after = widget.photos.last;

  Widget _picker(String label, ProgressPhoto selected, ValueChanged<ProgressPhoto> onPick) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 13)),
        const SizedBox(height: 6),
        SizedBox(
          height: 74,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: widget.photos.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final photo = widget.photos[index];
              final active = photo == selected;
              return GestureDetector(
                onTap: () => onPick(photo),
                child: Container(
                  width: 58,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: active ? AppColors.lime : Colors.transparent, width: 2),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: _photoImage(photo),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final days = after.date.difference(before.date).inDays.abs();
    return Scaffold(
      appBar: AppBar(title: const Text('Before / After')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
        children: [
          Text(
            days == 0 ? 'Same day' : '$days days of progress',
            style: const TextStyle(color: AppColors.lime, fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Drag the line to compare.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          BeforeAfterView(
            before: _photoImage(before),
            after: _photoImage(after),
            beforeLabel: 'Before · ${shortDate(before.date)}',
            afterLabel: 'After · ${shortDate(after.date)}',
          ),
          const SizedBox(height: 18),
          _picker('Before photo', before, (p) => setState(() => before = p)),
          const SizedBox(height: 12),
          _picker('After photo', after, (p) => setState(() => after = p)),
        ],
      ),
    );
  }
}

// Two pictures on top of each other. The "before" picture is shown left of
// the line, the "after" picture right of it. Dragging moves the line.
class BeforeAfterView extends StatefulWidget {
  final Widget before;
  final Widget after;
  final String beforeLabel;
  final String afterLabel;

  const BeforeAfterView({
    super.key,
    required this.before,
    required this.after,
    required this.beforeLabel,
    required this.afterLabel,
  });

  @override
  State<BeforeAfterView> createState() => _BeforeAfterViewState();
}

class _BeforeAfterViewState extends State<BeforeAfterView> {
  double split = 0.5;

  Widget _label(String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(8)),
        child: Text(
          text,
          style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: AspectRatio(
        aspectRatio: 3 / 4,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            return GestureDetector(
              onHorizontalDragUpdate: (d) => setState(() {
                split = (split + d.delta.dx / width).clamp(0.0, 1.0).toDouble();
              }),
              onTapDown: (d) => setState(() => split = (d.localPosition.dx / width).clamp(0.0, 1.0).toDouble()),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  widget.after,
                  ClipRect(clipper: _LeftPart(split), child: widget.before),
                  Positioned(
                    left: width * split - 1.5,
                    top: 0,
                    bottom: 0,
                    child: Container(width: 3, color: AppColors.lime),
                  ),
                  Positioned(
                    left: width * split - 18,
                    top: constraints.maxHeight / 2 - 18,
                    child: Container(
                      width: 36,
                      height: 36,
                      decoration: const BoxDecoration(color: AppColors.lime, shape: BoxShape.circle),
                      child: const Icon(Icons.compare_arrows, color: AppColors.onLime, size: 22),
                    ),
                  ),
                  Positioned(left: 10, top: 10, child: _label(widget.beforeLabel)),
                  Positioned(right: 10, top: 10, child: _label(widget.afterLabel)),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _LeftPart extends CustomClipper<Rect> {
  final double fraction;

  _LeftPart(this.fraction);

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(_LeftPart oldClipper) => oldClipper.fraction != fraction;
}
