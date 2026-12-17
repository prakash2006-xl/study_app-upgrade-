import 'package:flutter/material.dart';
import 'rag_models.dart';

class RagModeBar extends StatelessWidget {
  final RagAnswerMode selectedMode;
  final ValueChanged<RagAnswerMode> onModeChanged;

  const RagModeBar({
    super.key,
    required this.selectedMode,
    required this.onModeChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ChoiceChip(
              label: const Text('My Materials'),
              selected: selectedMode == RagAnswerMode.myMaterials,
              onSelected: (_) => onModeChanged(RagAnswerMode.myMaterials),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Learn More'),
              selected: selectedMode == RagAnswerMode.learnMore,
              onSelected: (_) => onModeChanged(RagAnswerMode.learnMore),
            ),
            const SizedBox(width: 6),
            ChoiceChip(
              label: const Text('Research'),
              selected: selectedMode == RagAnswerMode.research,
              onSelected: (_) => onModeChanged(RagAnswerMode.research),
            ),
          ],
        ),
      ),
    );
  }
}
