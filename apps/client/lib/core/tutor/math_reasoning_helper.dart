import 'dart:math' as math;

class MathSolutionResult {
  final bool solved;
  final bool exceedsLocalMathScope;
  final String summary;
  final List<String> steps;

  const MathSolutionResult({
    required this.solved,
    this.exceedsLocalMathScope = false,
    required this.summary,
    this.steps = const [],
  });
}

/// Deterministic offline step-by-step solver for basic and intermediate
/// arithmetic, percentages, linear/quadratic equations, and power-rule derivatives.
/// Explicitly flags out-of-scope advanced problems instead of guessing.
class MathReasoningHelper {
  static MathSolutionResult solve(String input) {
    final normalized = input.trim();
    final lower = normalized.toLowerCase();

    if (RegExp(r'\b(triple integral|partial differential|eigenfunction|galois|contour integral|prove that.*for all)\b')
        .hasMatch(lower)) {
      return const MathSolutionResult(
        solved: false,
        exceedsLocalMathScope: true,
        summary: 'This advanced symbolic proof or calculus problem exceeds local deterministic math rules.',
      );
    }

    // 1. Symbolic power-rule derivative: e.g. "derivative of 3x^2 + 4x - 5" or "d/dx(3x^2 + 4x)"
    final derivMatch = RegExp(
      r'(?:derivative\s+of|differentiate|d/dx)\s*\(?\s*([0-9xX\^\+\-\s\.]+)\s*\)?',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (derivMatch != null) {
      final poly = derivMatch.group(1)!.replaceAll(' ', '');
      final deriv = _differentiatePolynomial(poly);
      if (deriv != null) {
        return deriv;
      }
    }

    // 2. Percentage: e.g. "15% of 240"
    final pctMatch = RegExp(r'(\d+(?:\.\d+)?)\s*%\s*of\s*(\d+(?:\.\d+)?)', caseSensitive: false)
        .firstMatch(normalized);
    if (pctMatch != null) {
      final pct = double.parse(pctMatch.group(1)!);
      final base = double.parse(pctMatch.group(2)!);
      final ans = (pct / 100.0) * base;
      return MathSolutionResult(
        solved: true,
        summary: '$pct% of $base = ${_fmtNum(ans)}',
        steps: [
          'Step 1: Convert percentage to decimal: $pct / 100 = ${_fmtNum(pct / 100.0)}',
          'Step 2: Multiply by $base: ${_fmtNum(pct / 100.0)} × $base = ${_fmtNum(ans)}',
        ],
      );
    }

    // 3. Quadratic equation: ax^2 + bx + c = 0 (or = d)
    final quadEqMatch = RegExp(
      r'([+\-]?\d*\.?\d*)x\^2\s*([+\-]\s*\d*\.?\d*)x\s*([+\-]\s*\d+(?:\.\d+)?)\s*=\s*([+\-]?\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(normalized.replaceAll(' ', ''));
    if (quadEqMatch != null) {
      final a = _parseCoeff(quadEqMatch.group(1)!);
      final b = _parseCoeff(quadEqMatch.group(2)!);
      final cRaw = double.parse(quadEqMatch.group(3)!);
      final rhs = double.parse(quadEqMatch.group(4)!);
      final c = cRaw - rhs;
      if (a != 0) {
        return _solveQuadratic(a, b, c);
      }
    }

    // 4. Linear equation: e.g. "2x + 5 = 15" or "3x - 4 = 11"
    final linearMatch = RegExp(
      r'([+\-]?\d*\.?\d*)x\s*([+\-]\s*\d+(?:\.\d+)?)?\s*=\s*([+\-]?\d+(?:\.\d+)?)',
      caseSensitive: false,
    ).firstMatch(normalized.replaceAll(' ', ''));
    if (linearMatch != null && !normalized.contains('x^')) {
      final a = _parseCoeff(linearMatch.group(1)!);
      final b = linearMatch.group(2) != null ? double.parse(linearMatch.group(2)!) : 0.0;
      final rhs = double.parse(linearMatch.group(3)!);
      if (a != 0) {
        final isolatedRhs = rhs - b;
        final x = isolatedRhs / a;
        return MathSolutionResult(
          solved: true,
          summary: 'x = ${_fmtNum(x)}',
          steps: [
            'Equation: ${_fmtNum(a)}x ${b >= 0 ? '+ ${_fmtNum(b)}' : '- ${_fmtNum(b.abs())}'} = ${_fmtNum(rhs)}',
            'Step 1: Isolate x term: ${_fmtNum(a)}x = ${_fmtNum(rhs)} - (${_fmtNum(b)}) = ${_fmtNum(isolatedRhs)}',
            'Step 2: Divide both sides by ${_fmtNum(a)}: x = ${_fmtNum(isolatedRhs)} / ${_fmtNum(a)} = ${_fmtNum(x)}',
          ],
        );
      }
    }

    // 5. Arithmetic expression extraction (e.g. "solve (12 + 8) * 3 / 2" or "what is 2^5 + 10")
    final exprMatch = RegExp(r'([0-9\(\)\+\-\*/\^\.\s]{3,})').firstMatch(normalized);
    if (exprMatch != null) {
      final candidate = exprMatch.group(1)!.trim();
      if (RegExp(r'[\+\-\*/\^]').hasMatch(candidate) && RegExp(r'\d').hasMatch(candidate)) {
        try {
          final val = _evaluateArithmetic(candidate);
          return MathSolutionResult(
            solved: true,
            summary: '$candidate = ${_fmtNum(val)}',
            steps: [
              'Step 1: Parse operator precedence (parentheses, exponents, multiply/divide, add/subtract) on "$candidate"',
              'Step 2: Evaluated result = ${_fmtNum(val)}',
            ],
          );
        } catch (_) {}
      }
    }

    return const MathSolutionResult(
      solved: false,
      exceedsLocalMathScope: true,
      summary: 'No deterministic local math pattern matched this problem.',
    );
  }

  static MathSolutionResult _solveQuadratic(double a, double b, double c) {
    final disc = (b * b) - (4 * a * c);
    final steps = <String>[
      'Standard form: ${_fmtNum(a)}x^2 + (${_fmtNum(b)})x + (${_fmtNum(c)}) = 0',
      'Step 1: Compute discriminant Δ = b^2 - 4ac = (${_fmtNum(b)})^2 - 4(${_fmtNum(a)})(${_fmtNum(c)}) = ${_fmtNum(disc)}',
    ];
    if (disc < 0) {
      final realPart = -b / (2 * a);
      final imagPart = math.sqrt(-disc) / (2 * a);
      steps.add('Step 2: Discriminant < 0 -> complex conjugate roots: ${_fmtNum(realPart)} ± ${_fmtNum(imagPart)}i');
      return MathSolutionResult(
        solved: true,
        summary: 'x = ${_fmtNum(realPart)} ± ${_fmtNum(imagPart)}i',
        steps: steps,
      );
    }
    final sqrtD = math.sqrt(disc);
    final x1 = (-b + sqrtD) / (2 * a);
    final x2 = (-b - sqrtD) / (2 * a);
    steps.add('Step 2: Apply quadratic formula x = (-b ± √Δ) / (2a) = (${_fmtNum(-b)} ± ${_fmtNum(sqrtD)}) / ${_fmtNum(2 * a)}');
    steps.add('Step 3: Roots: x1 = ${_fmtNum(x1)}, x2 = ${_fmtNum(x2)}');
    return MathSolutionResult(
      solved: true,
      summary: x1 == x2 ? 'x = ${_fmtNum(x1)}' : 'x1 = ${_fmtNum(x1)}, x2 = ${_fmtNum(x2)}',
      steps: steps,
    );
  }

  static MathSolutionResult? _differentiatePolynomial(String poly) {
    final termRegex = RegExp(r'([+\-]?\d*\.?\d*)(x(?:\^(\d+))?)?');
    final terms = <String>[];
    final steps = <String>['Apply power rule d/dx(a*x^n) = a*n*x^(n-1) term by term:'];
    int cursor = 0;

    for (final m in termRegex.allMatches(poly)) {
      if (m.group(0)!.isEmpty) continue;
      if (m.start != cursor) continue;
      cursor = m.end;

      final coeffStr = m.group(1) ?? '';
      final hasX = m.group(2) != null;
      final power = hasX ? (m.group(3) != null ? int.parse(m.group(3)!) : 1) : 0;
      final coeff = _parseCoeff(coeffStr.isEmpty ? '1' : coeffStr, allowZeroWithoutX: !hasX);

      if (power == 0) {
        steps.add('• d/dx(${m.group(0)}) = 0 (constant rule)');
        continue;
      }

      final newCoeff = coeff * power;
      final newPower = power - 1;
      final formattedTerm = newPower == 0
          ? _fmtNum(newCoeff)
          : (newPower == 1 ? '${_fmtNum(newCoeff)}x' : '${_fmtNum(newCoeff)}x^$newPower');
      steps.add('• d/dx(${m.group(0)}) = $formattedTerm');
      terms.add(newCoeff >= 0 && terms.isNotEmpty ? '+ $formattedTerm' : formattedTerm);
    }

    if (cursor != poly.length || steps.length <= 1) return null;
    final expr = terms.isEmpty ? '0' : terms.join(' ');
    return MathSolutionResult(
      solved: true,
      summary: 'd/dx($poly) = $expr',
      steps: steps,
    );
  }

  static double _parseCoeff(String raw, {bool allowZeroWithoutX = false}) {
    if (raw.isEmpty || raw == '+') return allowZeroWithoutX ? 0 : 1;
    if (raw == '-') return -1;
    return double.parse(raw);
  }

  static double _evaluateArithmetic(String expr) {
    final parser = _ArithmeticParser(expr.replaceAll(' ', ''));
    final val = parser.parseExpression();
    if (parser.pos < parser.input.length) {
      throw const FormatException('Unexpected trailing character');
    }
    return val;
  }

  static String _fmtNum(double v) {
    if ((v - v.roundToDouble()).abs() < 1e-9) {
      return v.round().toString();
    }
    return v.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
}

class _ArithmeticParser {
  final String input;
  int pos = 0;

  _ArithmeticParser(this.input);

  double parseExpression() {
    double x = parseTerm();
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '+') {
        pos++;
        x += parseTerm();
      } else if (ch == '-') {
        pos++;
        x -= parseTerm();
      } else {
        break;
      }
    }
    return x;
  }

  double parseTerm() {
    double x = parsePower();
    while (pos < input.length) {
      final ch = input[pos];
      if (ch == '*') {
        pos++;
        x *= parsePower();
      } else if (ch == '/') {
        pos++;
        final d = parsePower();
        if (d == 0) throw const FormatException('Division by zero');
        x /= d;
      } else {
        break;
      }
    }
    return x;
  }

  double parsePower() {
    double base = parseFactor();
    if (pos < input.length && input[pos] == '^') {
      pos++;
      final exp = parsePower();
      return math.pow(base, exp).toDouble();
    }
    return base;
  }

  double parseFactor() {
    if (pos < input.length && input[pos] == '+') {
      pos++;
      return parseFactor();
    }
    if (pos < input.length && input[pos] == '-') {
      pos++;
      return -parseFactor();
    }
    if (pos < input.length && input[pos] == '(') {
      pos++;
      final val = parseExpression();
      if (pos >= input.length || input[pos] != ')') {
        throw const FormatException('Missing closing parenthesis');
      }
      pos++;
      return val;
    }
    final start = pos;
    while (pos < input.length &&
        (RegExp(r'[0-9.]').hasMatch(input[pos]))) {
      pos++;
    }
    if (start == pos) throw const FormatException('Expected number');
    return double.parse(input.substring(start, pos));
  }
}
