import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/jeda_colors.dart';
import '../theme/jeda_radii.dart';
import '../theme/jeda_typography.dart';

/// Clean 24-hour time range picker using Start/End cards + dual drum/wheel pickers
/// (Hours 00–23 & Minutes 00–59), designed for effortless one-thumb precision without
/// circular drag jitter.
class ScheduleTimeWheelPicker extends StatefulWidget {
  final TimeOfDay startTime;
  final TimeOfDay endTime;
  final ValueChanged<TimeOfDay> onStartTimeChanged;
  final ValueChanged<TimeOfDay> onEndTimeChanged;

  const ScheduleTimeWheelPicker({
    super.key,
    required this.startTime,
    required this.endTime,
    required this.onStartTimeChanged,
    required this.onEndTimeChanged,
  });

  @override
  State<ScheduleTimeWheelPicker> createState() => _ScheduleTimeWheelPickerState();
}

class _ScheduleTimeWheelPickerState extends State<ScheduleTimeWheelPicker> {
  bool _editingStart = true;
  bool _syncing = false;
  late FixedExtentScrollController _hourController;
  late FixedExtentScrollController _minuteController;

  TimeOfDay get _activeTime => _editingStart ? widget.startTime : widget.endTime;

  @override
  void initState() {
    super.initState();
    _hourController = FixedExtentScrollController(initialItem: _activeTime.hour);
    _minuteController = FixedExtentScrollController(initialItem: _activeTime.minute);
  }

  @override
  void dispose() {
    _hourController.dispose();
    _minuteController.dispose();
    super.dispose();
  }

  void _selectTarget({required bool isStart}) {
    if (_editingStart == isStart) return;
    setState(() => _editingStart = isStart);
    final target = _activeTime;
    _syncing = true;
    _hourController.jumpToItem(target.hour);
    _minuteController.jumpToItem(target.minute);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncing = false;
    });
  }

  void _onHourChanged(int rawIndex) {
    if (_syncing) return;
    final hour = ((rawIndex % 24) + 24) % 24;
    final current = _activeTime;
    if (hour == current.hour) return;
    HapticFeedback.selectionClick();
    final updated = TimeOfDay(hour: hour, minute: current.minute);
    if (_editingStart) {
      widget.onStartTimeChanged(updated);
    } else {
      widget.onEndTimeChanged(updated);
    }
  }

  void _onMinuteChanged(int rawIndex) {
    if (_syncing) return;
    final minute = ((rawIndex % 60) + 60) % 60;
    final current = _activeTime;
    if (minute == current.minute) return;
    HapticFeedback.selectionClick();
    final updated = TimeOfDay(hour: current.hour, minute: minute);
    if (_editingStart) {
      widget.onStartTimeChanged(updated);
    } else {
      widget.onEndTimeChanged(updated);
    }
  }

  String _formatTime(TimeOfDay t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  String _formatDurationSummary() {
    final startMin = widget.startTime.hour * 60 + widget.startTime.minute;
    final endMin = widget.endTime.hour * 60 + widget.endTime.minute;
    int diff = endMin - startMin;
    if (diff <= 0) diff += 24 * 60;
    final hours = diff ~/ 60;
    final mins = diff % 60;
    if (mins == 0) return 'Durasi fokus: $hours jam';
    if (hours == 0) return 'Durasi fokus: $mins menit';
    return 'Durasi fokus: $hours jam $mins menit';
  }

  @override
  Widget build(BuildContext context) {
    final active = _activeTime;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Start & End selector cards
        Row(
          children: [
            Expanded(
              child: _buildTimeCard(
                label: 'Mulai',
                timeText: _formatTime(widget.startTime),
                icon: Icons.play_circle_outline_rounded,
                isSelected: _editingStart,
                onTap: () => _selectTarget(isStart: true),
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 10),
              child: Icon(
                Icons.arrow_forward_rounded,
                size: 20,
                color: JedaColors.textTertiary,
              ),
            ),
            Expanded(
              child: _buildTimeCard(
                label: 'Selesai',
                timeText: _formatTime(widget.endTime),
                icon: Icons.flag_outlined,
                isSelected: !_editingStart,
                onTap: () => _selectTarget(isStart: false),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text(
          _formatDurationSummary(),
          style: JedaTypography.caption.copyWith(
            color: JedaColors.primaryDark,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 14),

        // Dual drum/wheel picker (Hours 00–23 | Minutes 00–59)
        Container(
          height: 176,
          decoration: BoxDecoration(
            color: JedaColors.surfaceSecondary,
            borderRadius: JedaRadii.borderR16,
            border: Border.all(color: JedaColors.border),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Center selection band
              IgnorePointer(
                child: Container(
                  height: 44,
                  margin: const EdgeInsets.symmetric(horizontal: 14),
                  decoration: BoxDecoration(
                    color: JedaColors.primarySoft.withValues(alpha: 0.75),
                    borderRadius: JedaRadii.borderR12,
                    border: Border.all(color: JedaColors.primary.withValues(alpha: 0.35)),
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 84,
                    child: ListWheelScrollView.useDelegate(
                      controller: _hourController,
                      itemExtent: 44,
                      perspective: 0.003,
                      diameterRatio: 1.5,
                      squeeze: 1.08,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: _onHourChanged,
                      childDelegate: ListWheelChildLoopingListDelegate(
                        children: List.generate(24, (h) {
                          final isSelected = h == active.hour;
                          return Center(
                            child: Text(
                              h.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: isSelected ? 24 : 18,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected
                                    ? JedaColors.primaryDark
                                    : JedaColors.textTertiary,
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      ':',
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: JedaColors.primaryDark,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 84,
                    child: ListWheelScrollView.useDelegate(
                      controller: _minuteController,
                      itemExtent: 44,
                      perspective: 0.003,
                      diameterRatio: 1.5,
                      squeeze: 1.08,
                      physics: const FixedExtentScrollPhysics(),
                      onSelectedItemChanged: _onMinuteChanged,
                      childDelegate: ListWheelChildLoopingListDelegate(
                        children: List.generate(60, (m) {
                          final isSelected = m == active.minute;
                          return Center(
                            child: Text(
                              m.toString().padLeft(2, '0'),
                              style: TextStyle(
                                fontSize: isSelected ? 24 : 18,
                                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                                color: isSelected
                                    ? JedaColors.primaryDark
                                    : JedaColors.textTertiary,
                              ),
                            ),
                          );
                        }),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _editingStart
              ? 'Geser roda di atas untuk mengatur jam Mulai'
              : 'Geser roda di atas untuk mengatur jam Selesai',
          style: JedaTypography.caption.copyWith(color: JedaColors.textTertiary),
        ),
      ],
    );
  }

  Widget _buildTimeCard({
    required String label,
    required String timeText,
    required IconData icon,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: JedaRadii.borderR12,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: isSelected ? JedaColors.primarySoft : JedaColors.surfaceSecondary,
          borderRadius: JedaRadii.borderR12,
          border: Border.all(
            color: isSelected ? JedaColors.primary : JedaColors.border,
            width: isSelected ? 1.6 : 1.0,
          ),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: isSelected ? JedaColors.primaryDark : JedaColors.textSecondary,
                ),
                const SizedBox(width: 5),
                Text(
                  label,
                  style: JedaTypography.caption.copyWith(
                    color: isSelected ? JedaColors.primaryDark : JedaColors.textSecondary,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              timeText,
              style: JedaTypography.heading2.copyWith(
                fontSize: 22,
                color: isSelected ? JedaColors.primaryDark : JedaColors.textPrimary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
