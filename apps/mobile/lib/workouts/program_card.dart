import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'workout_service.dart';

/// The program the person follows: what is next and how far they have got.
/// Shown on Home and on the Workouts tab. Without [onTap] it cannot be opened.
class ProgramCard extends StatelessWidget {
  const ProgramCard({
    super.key,
    required this.current,
    this.onTap,
    this.finishedText = 'Finished. Choose another program below.',
  });

  final MyProgram current;
  final VoidCallback? onTap;

  /// Where to find another program, which depends on the screen.
  final String finishedText;

  @override
  Widget build(BuildContext context) {
    final String status;
    if (current.finished) {
      status = finishedText;
    } else if (!current.available) {
      status = 'This program is not available right now.';
    } else {
      status = 'Week ${current.nextWeek}, next: ${current.nextTitle}';
    }
    const onCard = Colors.white;
    return Material(
      color: AppColors.cobalt,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Your program', style: TextStyle(color: Colors.white70)),
              const SizedBox(height: 4),
              Text(
                current.title,
                style: const TextStyle(
                  fontFamily: condensedFont,
                  fontWeight: FontWeight.w700,
                  fontSize: 28,
                  color: onCard,
                ),
              ),
              const SizedBox(height: 8),
              Text(status, style: const TextStyle(color: onCard, fontSize: 16)),
              const SizedBox(height: 16),
              // The text below says the same; the bar alone reads as a bare number.
              ExcludeSemantics(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: current.total == 0 ? 0 : current.done / current.total,
                    minHeight: 8,
                    color: AppColors.tangerine,
                    backgroundColor: Colors.white24,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${current.done} of ${current.total} done',
                style: const TextStyle(color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
