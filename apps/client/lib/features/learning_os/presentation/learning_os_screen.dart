import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';

import '../../../core/learning_os/exam_engine_service.dart';
import '../../../core/learning_os/flashcard_engine_service.dart';
import '../../../core/learning_os/knowledge_workspace_service.dart';
import '../../../core/learning_os/quiz_engine_service.dart';
import '../../../core/learning_os/revision_planner_service.dart';

class LearningOsScreen extends ConsumerStatefulWidget {
  final int initialTabIndex;
  const LearningOsScreen({super.key, this.initialTabIndex = 0});

  @override
  ConsumerState<LearningOsScreen> createState() => _LearningOsScreenState();
}

class _LearningOsScreenState extends ConsumerState<LearningOsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 5,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 4),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Learning OS Studio'),
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(icon: Icon(Icons.assignment_outlined), text: 'Exam Engine'),
            Tab(icon: Icon(Icons.quiz_outlined), text: 'Quiz Engine'),
            Tab(icon: Icon(Icons.style_outlined), text: 'Flashcards'),
            Tab(icon: Icon(Icons.event_note_outlined), text: 'Revision'),
            Tab(icon: Icon(Icons.account_tree_outlined), text: 'Workspace'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _ExamEngineTab(),
          _QuizEngineTab(),
          _FlashcardsTab(),
          _RevisionPlannerTab(),
          _KnowledgeWorkspaceTab(),
        ],
      ),
    );
  }
}

class _ExamEngineTab extends ConsumerStatefulWidget {
  const _ExamEngineTab();

  @override
  ConsumerState<_ExamEngineTab> createState() => _ExamEngineTabState();
}

class _ExamEngineTabState extends ConsumerState<_ExamEngineTab> {
  final TextEditingController _questionController = TextEditingController();
  ExamMarkScheme _scheme = ExamMarkScheme.marks5;
  ExamAnswerResult? _result;
  bool _loading = false;

  @override
  void dispose() {
    _questionController.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final q = _questionController.text.trim();
    if (q.isEmpty) return;
    setState(() => _loading = true);
    final service = await ref.read(examEngineServiceProvider.future);
    final res = await service.generateExamAnswer(question: q, scheme: _scheme);
    if (!mounted) return;
    setState(() {
      _result = res;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          children: ExamMarkScheme.values.map((m) {
            return ChoiceChip(
              label: Text('${m.marks}-Mark'),
              selected: _scheme == m,
              onSelected: (_) => setState(() => _scheme = m),
            );
          }).toList(),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _questionController,
                decoration: const InputDecoration(
                  hintText: 'Enter exam question from your study materials...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onSubmitted: (_) => _generate(),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _loading ? null : _generate,
              child: const Text('Draft'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (_loading)
          const Center(child: CircularProgressIndicator())
        else if (_result == null)
          const Text('Select mark length (2, 5, 10, or 16) and enter a question to generate a cited exam answer offline.')
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_result!.hasWarnings && _result!.warning != null) ...[
                    Text(
                      _result!.warning!,
                      style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
                    ),
                    const SizedBox(height: 8),
                  ],
                  SelectableText(_result!.formattedAnswer),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _QuizEngineTab extends ConsumerStatefulWidget {
  const _QuizEngineTab();

  @override
  ConsumerState<_QuizEngineTab> createState() => _QuizEngineTabState();
}

class _QuizEngineTabState extends ConsumerState<_QuizEngineTab> {
  final TextEditingController _titleController = TextEditingController(text: 'Offline Study Quiz');
  QuizRecord? _activeQuiz;
  List<QuizQuestionRecord> _questions = const [];
  final Map<String, String> _answers = {};
  QuizAttemptRecord? _lastAttempt;
  List<QuizRecord> _history = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _loadQuizzes();
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  Future<void> _loadQuizzes() async {
    setState(() => _loading = true);
    final service = await ref.read(quizEngineServiceProvider.future);
    final all = await service.getAllQuizzes();
    if (!mounted) return;
    setState(() {
      _history = all;
      _loading = false;
    });
  }

  Future<void> _generateQuiz() async {
    setState(() => _loading = true);
    final service = await ref.read(quizEngineServiceProvider.future);
    final created = await service.generateQuiz(
      title: _titleController.text.trim().isEmpty ? 'Offline Study Quiz' : _titleController.text.trim(),
    );
    if (!mounted) return;
    setState(() {
      _activeQuiz = created.quiz;
      _questions = created.questions;
      _answers.clear();
      _lastAttempt = null;
      _loading = false;
    });
    _loadQuizzes();
  }

  Future<void> _submitQuiz() async {
    if (_activeQuiz == null) return;
    final service = await ref.read(quizEngineServiceProvider.future);
    final attempt = await service.submitAttempt(
      quizId: _activeQuiz!.id,
      userAnswers: _answers,
    );
    if (!mounted) return;
    setState(() => _lastAttempt = attempt);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleController,
                decoration: const InputDecoration(
                  labelText: 'Quiz Title',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton.tonal(
              onPressed: _generateQuiz,
              child: const Text('Generate'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (_questions.isEmpty && _activeQuiz != null)
          const Text('No indexed document passages available yet. Import and process study documents first.')
        else if (_questions.isNotEmpty) ...[
          if (_lastAttempt != null)
            Card(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Score: ${(_lastAttempt!.score * 100).round()}% (${_lastAttempt!.totalQuestions} questions graded)',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ..._questions.map((q) {
            return Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(q.prompt, style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (q.sourceCitation != null)
                      Text('Source: ${q.sourceCitation}', style: const TextStyle(fontSize: 11, color: Colors.grey)),
                    const SizedBox(height: 8),
                    if (q.questionType == 'mcq')
                      RadioGroup<String>(
                        groupValue: _answers[q.id],
                        onChanged: (val) {
                          if (val != null) setState(() => _answers[q.id] = val);
                        },
                        child: Column(
                          children: q.options
                              .map(
                                (opt) => RadioListTile<String>(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(opt, style: const TextStyle(fontSize: 13)),
                                  value: opt,
                                ),
                              )
                              .toList(),
                        ),
                      )
                    else
                      TextField(
                        decoration: const InputDecoration(
                          hintText: 'Type your short answer...',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        onChanged: (val) => _answers[q.id] = val,
                      ),
                    if (_lastAttempt != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Answer: ${q.correctAnswer}\n${q.explanation}',
                        style: const TextStyle(fontSize: 12, color: Colors.greenAccent),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
          FilledButton(
            onPressed: _submitQuiz,
            child: const Text('Submit & Grade'),
          ),
        ] else
          Text('Saved Quizzes: ${_history.length}. Tap Generate to create a grounded quiz from your library.'),
      ],
    );
  }
}

class _FlashcardsTab extends ConsumerStatefulWidget {
  const _FlashcardsTab();

  @override
  ConsumerState<_FlashcardsTab> createState() => _FlashcardsTabState();
}

class _FlashcardsTabState extends ConsumerState<_FlashcardsTab> {
  List<FlashcardRecord> _dueCards = const [];
  List<FlashcardRecord> _allCards = const [];
  bool _showBack = false;
  bool _loading = true;
  final TextEditingController _frontCtrl = TextEditingController();
  final TextEditingController _backCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _frontCtrl.dispose();
    _backCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final service = await ref.read(flashcardEngineServiceProvider.future);
    final due = await service.getDueFlashcards();
    final all = await service.getAllFlashcards();
    if (!mounted) return;
    setState(() {
      _dueCards = due;
      _allCards = all;
      _showBack = false;
      _loading = false;
    });
  }

  Future<void> _generateFromLibrary() async {
    final service = await ref.read(flashcardEngineServiceProvider.future);
    await service.generateFromDocuments();
    await _load();
  }

  Future<void> _addManual() async {
    if (_frontCtrl.text.trim().isEmpty || _backCtrl.text.trim().isEmpty) return;
    final service = await ref.read(flashcardEngineServiceProvider.future);
    await service.createFlashcard(front: _frontCtrl.text, back: _backCtrl.text);
    _frontCtrl.clear();
    _backCtrl.clear();
    await _load();
  }

  Future<void> _rateCard(String cardId, int quality) async {
    final service = await ref.read(flashcardEngineServiceProvider.future);
    await service.reviewFlashcard(cardId, quality);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    final current = _dueCards.isNotEmpty ? _dueCards.first : null;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.spaceBetween,
          children: [
            Text('Due: ${_dueCards.length} • Total: ${_allCards.length} • Weak: ${_allCards.where((c) => c.isWeakCard).length}'),
            FilledButton.tonalIcon(
              onPressed: _generateFromLibrary,
              icon: const Icon(Icons.auto_awesome, size: 16),
              label: const Text('Auto-Generate'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (current != null)
          Card(
            child: InkWell(
              onTap: () => setState(() => _showBack = !_showBack),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    Text(
                      _showBack ? 'ANSWER' : 'PROMPT (tap to flip)',
                      style: const TextStyle(fontSize: 11, color: Colors.grey),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      _showBack ? current.back : current.front,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
                    ),
                    if (_showBack) ...[
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        children: [
                          OutlinedButton(onPressed: () => _rateCard(current.id, 1), child: const Text('Again')),
                          OutlinedButton(onPressed: () => _rateCard(current.id, 3), child: const Text('Hard')),
                          FilledButton.tonal(onPressed: () => _rateCard(current.id, 4), child: const Text('Good')),
                          FilledButton(onPressed: () => _rateCard(current.id, 5), child: const Text('Easy')),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text('No flashcards due right now. Add a card below or auto-generate from study materials.'),
            ),
          ),
        const Divider(height: 28),
        TextField(
          controller: _frontCtrl,
          decoration: const InputDecoration(labelText: 'New Card Front', border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _backCtrl,
          decoration: const InputDecoration(labelText: 'New Card Back', border: OutlineInputBorder(), isDense: true),
        ),
        const SizedBox(height: 8),
        FilledButton(onPressed: _addManual, child: const Text('Add Flashcard')),
      ],
    );
  }
}

class _RevisionPlannerTab extends ConsumerStatefulWidget {
  const _RevisionPlannerTab();

  @override
  ConsumerState<_RevisionPlannerTab> createState() => _RevisionPlannerTabState();
}

class _RevisionPlannerTabState extends ConsumerState<_RevisionPlannerTab> {
  List<RevisionPlanRecord> _plans = const [];
  bool _loading = true;
  final TextEditingController _titleCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final service = await ref.read(revisionPlannerServiceProvider.future);
    final items = await service.getAllPlans();
    if (!mounted) return;
    setState(() {
      _plans = items;
      _loading = false;
    });
  }

  Future<void> _autoSchedule() async {
    final service = await ref.read(revisionPlannerServiceProvider.future);
    await service.generateWeakTopicSchedule(
      examDate: DateTime.now().add(const Duration(days: 14)),
    );
    await _load();
  }

  Future<void> _addCustomPlan() async {
    if (_titleCtrl.text.trim().isEmpty) return;
    final service = await ref.read(revisionPlannerServiceProvider.future);
    await service.createPlanItem(
      title: _titleCtrl.text,
      scheduledDate: DateTime.now().add(const Duration(days: 1)),
    );
    _titleCtrl.clear();
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  hintText: 'Add revision topic...',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(onPressed: _addCustomPlan, child: const Text('Add')),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _autoSchedule,
          icon: const Icon(Icons.auto_fix_high, size: 18),
          label: const Text('Auto-Schedule Weak Topics (14-Day Exam Horizon)'),
        ),
        const SizedBox(height: 12),
        if (_plans.isEmpty)
          const Text('No revision tasks scheduled yet.')
        else
          ..._plans.map((plan) {
            return CheckboxListTile(
              value: plan.isCompleted,
              title: Text(plan.title),
              subtitle: Text(
                'Target: ${DateFormat.yMMMd().format(plan.scheduledDate)} • Priority P${plan.priority}',
              ),
              secondary: IconButton(
                tooltip: 'Delay +1 day',
                icon: const Icon(Icons.schedule),
                onPressed: () async {
                  final service = await ref.read(revisionPlannerServiceProvider.future);
                  await service.reschedulePlanItem(
                    plan.id,
                    plan.scheduledDate.add(const Duration(days: 1)),
                  );
                  await _load();
                },
              ),
              onChanged: (val) async {
                final service = await ref.read(revisionPlannerServiceProvider.future);
                await service.toggleCompleted(plan.id, val ?? false);
                await _load();
              },
            );
          }),
      ],
    );
  }
}

class _KnowledgeWorkspaceTab extends ConsumerStatefulWidget {
  const _KnowledgeWorkspaceTab();

  @override
  ConsumerState<_KnowledgeWorkspaceTab> createState() => _KnowledgeWorkspaceTabState();
}

class _KnowledgeWorkspaceTabState extends ConsumerState<_KnowledgeWorkspaceTab> {
  ConceptMapSnapshot? _map;
  List<ExtractedFormulaEntry> _formulas = const [];
  String _mermaid = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final service = await ref.read(knowledgeWorkspaceServiceProvider.future);
    final map = await service.loadConceptMap();
    final formulas = await service.extractFormulaSheet();
    final mermaid = await service.buildMermaidConceptDiagram();
    if (!mounted) return;
    setState(() {
      _map = map;
      _formulas = formulas;
      _mermaid = mermaid;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Concept Map (${_map?.topics.length ?? 0} topics, ${_map?.relationships.length ?? 0} links)',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: SelectableText(_mermaid.isEmpty ? 'No topics mapped yet.' : _mermaid),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Extracted Formula Sheet (${_formulas.length})',
          style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_formulas.isEmpty)
          const Text('No equations detected in indexed materials yet.')
        else
          ..._formulas.map(
            (f) => ListTile(
              dense: true,
              leading: const Icon(Icons.functions, size: 18),
              title: Text(f.expression),
              subtitle: Text('${f.citation}${f.heading != null ? " • ${f.heading}" : ""}'),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: () async {
            final service = await ref.read(knowledgeWorkspaceServiceProvider.future);
            await service.saveEditableNote(
              id: const Uuid().v4(),
              title: 'Formula & Concept Snapshot',
              content: _formulas.isEmpty
                  ? _mermaid
                  : _formulas.map((f) => '${f.expression} ${f.citation}').join('\n'),
            );
            if (!context.mounted) return;
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Saved snapshot into Quick Notes.')),
            );
          },
          icon: const Icon(Icons.note_add_outlined),
          label: const Text('Save Formula Sheet to Notes'),
        ),
      ],
    );
  }
}
