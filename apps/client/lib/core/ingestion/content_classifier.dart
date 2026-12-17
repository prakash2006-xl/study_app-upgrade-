import 'package:path/path.dart' as p;
import 'ingestion_models.dart';

/// Content-first academic classifier extracting subjects, units, multiple topics,
/// keywords, and document type from actual text signals. Filenames and folders are
/// used only as low-weight supplementary clues.
class ContentClassifier {
  static const Set<String> _stopWords = {
    'the', 'and', 'for', 'with', 'that', 'this', 'from', 'are', 'was', 'were',
    'have', 'has', 'had', 'not', 'but', 'can', 'will', 'into', 'than', 'then',
    'when', 'where', 'which', 'what', 'who', 'how', 'why', 'about', 'using',
    'used', 'use', 'also', 'more', 'most', 'such', 'some', 'many', 'each',
    'other', 'these', 'those', 'their', 'there', 'they', 'them', 'your', 'our',
    'page', 'slide', 'chapter', 'section', 'notes', 'study', 'pdf', 'docx',
    'pptx', 'txt', 'between', 'under', 'over', 'through', 'because', 'while',
  };

  static const Map<String, List<String>> _subjectLexicon = {
    'Machine Learning': [
      'gradient', 'descent', 'regression', 'classification', 'neural', 'network',
      'backpropagation', 'svm', 'support', 'vector', 'kernel', 'clustering',
      'kmeans', 'overfitting', 'regularization', 'epoch', 'loss', 'training',
      'supervised', 'unsupervised', 'transformer', 'attention', 'matrix',
    ],
    'Computer Science': [
      'algorithm', 'complexity', 'recursion', 'binary', 'tree', 'graph', 'dijkstra',
      'database', 'sql', 'normalization', 'operating', 'process', 'thread',
      'deadlock', 'compiler', 'socket', 'tcp', 'http', 'cache', 'memory',
      'pointer', 'stack', 'queue', 'sorting',
    ],
    'Mathematics': [
      'derivative', 'integral', 'calculus', 'differential', 'equation', 'eigenvalue',
      'eigenvector', 'determinant', 'theorem', 'proof', 'probability', 'variance',
      'bayesian', 'gaussian', 'limit', 'polynomial', 'vector', 'matrix',
    ],
    'Physics': [
      'kinematics', 'velocity', 'acceleration', 'momentum', 'force', 'newton',
      'thermodynamics', 'entropy', 'enthalpy', 'quantum', 'photon', 'wave',
      'frequency', 'electric', 'magnetic', 'circuit', 'ohm', 'optics', 'gravity',
    ],
    'Chemistry': [
      'molecule', 'atom', 'orbital', 'covalent', 'ionic', 'stoichiometry',
      'reaction', 'catalyst', 'equilibrium', 'acid', 'base', 'ph', 'polymer',
      'alkane', 'benzene', 'oxidation', 'reduction', 'molar',
    ],
    'Biology': [
      'cell', 'mitochondria', 'ribosome', 'dna', 'rna', 'transcription',
      'translation', 'enzyme', 'photosynthesis', 'respiration', 'mitosis',
      'meiosis', 'genetics', 'allele', 'chromosome', 'protein', 'neuron',
      'metabolism', 'ecosystem',
    ],
    'Economics': [
      'inflation', 'gdp', 'elasticity', 'supply', 'demand', 'equilibrium',
      'monetary', 'fiscal', 'utility', 'monopoly', 'marginal', 'macroeconomics',
      'microeconomics', 'interest',
    ],
  };

  ClassificationAnalysis classify({
    required String documentTitle,
    required String fileType,
    required List<String> headings,
    required List<String> sampleTexts,
    String? folderNameHint,
    bool hasFormulas = false,
  }) {
    final fullText = sampleTexts.join('\n').trim();
    final contentLower = fullText.toLowerCase();
    final titleWithoutExt = p.basenameWithoutExtension(documentTitle);

    final contentWords = _extractSignificantTokens(contentLower);
    final frequency = <String, int>{};
    for (final w in contentWords) {
      frequency[w] = (frequency[w] ?? 0) + 1;
    }

    // Add title/folder clues only as weak tie-breakers (weight 1 vs content counts).
    for (final hintWord in _extractSignificantTokens('${titleWithoutExt.toLowerCase()} ${folderNameHint?.toLowerCase() ?? ''}')) {
      frequency.putIfAbsent(hintWord, () => 1);
    }

    // Score academic subjects primarily from extracted text frequency.
    String bestSubject = folderNameHint != null && folderNameHint.trim().isNotEmpty
        ? folderNameHint.trim()
        : 'General Study';
    int bestSubjectScore = 0;
    int secondSubjectScore = 0;

    for (final entry in _subjectLexicon.entries) {
      int score = 0;
      for (final term in entry.value) {
        score += (frequency[term] ?? 0);
      }
      if (score > bestSubjectScore) {
        secondSubjectScore = bestSubjectScore;
        bestSubjectScore = score;
        bestSubject = entry.key;
      } else if (score > secondSubjectScore) {
        secondSubjectScore = score;
      }
    }

    // Sort content keywords by frequency.
    final sortedTerms = frequency.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final keywords = sortedTerms.take(8).map((e) => e.key).toList();

    // Derive Unit from headings when available.
    String predictedUnit = 'Core Unit';
    for (final h in headings) {
      final cleaned = h.trim();
      if (RegExp(r'^(unit|chapter|module|part)\b', caseSensitive: false).hasMatch(cleaned)) {
        predictedUnit = _truncateTitle(cleaned, 60);
        break;
      }
    }

    // Derive multiple topic associations from headings first, then strong domain terms.
    final topics = <String>{};
    for (final h in headings) {
      final cleaned = _cleanHeading(h);
      if (cleaned.length >= 4 && !cleaned.toLowerCase().startsWith('table')) {
        topics.add(_truncateTitle(cleaned, 54));
      }
      if (topics.length >= 4) break;
    }

    if (topics.length < 2 && bestSubjectScore >= 2) {
      final matchedDomainTerms = (_subjectLexicon[bestSubject] ?? const <String>[])
          .where((term) => (frequency[term] ?? 0) > 0)
          .take(3);
      for (final term in matchedDomainTerms) {
        topics.add(_titleCase(term));
      }
    }

    if (topics.isEmpty) {
      final fallbackTopic = _cleanHeading(titleWithoutExt);
      topics.add(fallbackTopic.isEmpty ? 'General Topic' : _truncateTitle(fallbackTopic, 54));
    }

    final docType = _detectDocumentType(
      fileType: fileType,
      contentLower: contentLower,
      titleLower: documentTitle.toLowerCase(),
      hasFormulas: hasFormulas,
    );

    // Calibrate honest confidence score.
    double confidence;
    if (contentWords.length < 10) {
      confidence = 0.25;
    } else if (bestSubjectScore >= 4 && bestSubjectScore > secondSubjectScore * 1.4) {
      confidence = 0.86;
    } else if (bestSubjectScore >= 2 && headings.isNotEmpty) {
      confidence = 0.74;
    } else if (contentWords.length >= 30) {
      confidence = 0.58;
    } else {
      confidence = 0.42;
    }

    return ClassificationAnalysis(
      predictedSubject: bestSubject,
      predictedUnit: predictedUnit,
      predictedTopics: topics.take(4).toList(),
      keywords: keywords,
      docType: docType,
      confidence: confidence,
      needsUserConfirmation: confidence < 0.70,
    );
  }

  static String _detectDocumentType({
    required String fileType,
    required String contentLower,
    required String titleLower,
    required bool hasFormulas,
  }) {
    if (fileType == 'pptx' || titleLower.contains('slide')) return 'slides';
    if (const {'png', 'jpg', 'jpeg', 'webp'}.contains(fileType)) return 'image_note';
    if (contentLower.contains('syllabus') || contentLower.contains('course outcomes') || titleLower.contains('syllabus')) {
      return 'syllabus';
    }
    if (contentLower.contains('marks)') || contentLower.contains('question 1') || contentLower.contains('answer the following')) {
      return 'question_bank';
    }
    if (hasFormulas && contentLower.contains('formula')) {
      return 'formula_sheet';
    }
    if (contentLower.contains('theorem') || contentLower.contains('definition') || contentLower.length > 500) {
      return 'lecture_notes';
    }
    return 'study_document';
  }

  static List<String> _extractSignificantTokens(String text) {
    return text
        .replaceAll(RegExp(r'[^a-z0-9\s]+'), ' ')
        .split(RegExp(r'\s+'))
        .where((w) => w.length >= 3 && !_stopWords.contains(w))
        .toList();
  }

  static String _cleanHeading(String raw) {
    return raw
        .replaceAll(RegExp(r'^#+\s*'), '')
        .replaceAll(RegExp(r'^[0-9a-f]{8}_', caseSensitive: false), '')
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim();
  }

  static String _titleCase(String value) {
    if (value.isEmpty) return value;
    return value
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => '${w[0].toUpperCase()}${w.substring(1)}')
        .join(' ');
  }

  static String _truncateTitle(String value, int maxLen) {
    if (value.length <= maxLen) return value;
    return value.substring(0, maxLen).trim();
  }
}
