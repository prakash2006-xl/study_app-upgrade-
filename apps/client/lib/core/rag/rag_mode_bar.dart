import 'package:flutter/material.dart';
import '../ai/ai_gateway_models.dart';
import 'rag_models.dart';

class RagModeBar extends StatelessWidget {
  final RagAnswerMode selectedMode;
  final ValueChanged<RagAnswerMode> onModeChanged;
  final HybridAiMode? aiMode;
  final ValueChanged<HybridAiMode>? onAiModeChanged;

  const RagModeBar({
    super.key,
    required this.selectedMode,
    required this.onModeChanged,
    this.aiMode,
    this.onAiModeChanged,
  });

  String _aiModeLabel(HybridAiMode mode) {
    switch (mode) {
      case HybridAiMode.offlineFirst:
        return 'AI: Offline First';
      case HybridAiMode.balanced:
        return 'AI: Balanced';
      case HybridAiMode.advanced:
        return 'AI: Advanced';
    }
  }

  HybridAiMode _nextAiMode(HybridAiMode current) {
    switch (current) {
      case HybridAiMode.offlineFirst:
        return HybridAiMode.balanced;
      case HybridAiMode.balanced:
        return HybridAiMode.advanced;
      case HybridAiMode.advanced:
        return HybridAiMode.offlineFirst;
    }
  }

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
            if (aiMode != null && onAiModeChanged != null) ...[
              const SizedBox(width: 8),
              ActionChip(
                avatar: Icon(
                  aiMode == HybridAiMode.offlineFirst
                      ? Icons.offline_bolt_outlined
                      : Icons.cloud_queue_outlined,
                  size: 16,
                ),
                label: Text(_aiModeLabel(aiMode!)),
                onPressed: () => onAiModeChanged!(_nextAiMode(aiMode!)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class TutorQuickPromptsBar extends StatelessWidget {
  final void Function(String prompt, AiTaskType taskType) onPromptSelected;

  const TutorQuickPromptsBar({
    super.key,
    required this.onPromptSelected,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              label: const Text('Summarize'),
              onPressed: () => onPromptSelected('Summarize key concepts', AiTaskType.summarize),
            ),
            const SizedBox(width: 6),
            ActionChip(
              label: const Text('Exam Answer'),
              onPressed: () => onPromptSelected('5-mark answer for main concept', AiTaskType.examAnswer),
            ),
            const SizedBox(width: 6),
            ActionChip(
              label: const Text('Flashcards'),
              onPressed: () => onPromptSelected('Generate flashcards', AiTaskType.flashcards),
            ),
            const SizedBox(width: 6),
            ActionChip(
              label: const Text('Quiz'),
              onPressed: () => onPromptSelected('Create a short practice quiz', AiTaskType.quiz),
            ),
          ],
        ),
      ),
    );
  }
}
