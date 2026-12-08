import 'dart:math';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/game_board.dart';

class GameState {
  final int score;
  final int bestScore;
  final int combo;
  final int movesLeft;
  final int targetScore;
  final int level;
  final List<List<GemTile>> grid;
  final GemTile? selectedTile;
  final Set<String> hintCoords;
  final bool isGameOver;
  final bool isLevelCleared;

  const GameState({
    required this.score,
    this.bestScore = 0,
    this.combo = 0,
    required this.movesLeft,
    required this.targetScore,
    required this.level,
    required this.grid,
    this.selectedTile,
    this.hintCoords = const {},
    this.isGameOver = false,
    this.isLevelCleared = false,
  });

  GameState copyWith({
    int? score,
    int? bestScore,
    int? combo,
    int? movesLeft,
    int? targetScore,
    int? level,
    List<List<GemTile>>? grid,
    GemTile? selectedTile,
    bool clearSelected = false,
    Set<String>? hintCoords,
    bool? isGameOver,
    bool? isLevelCleared,
  }) {
    return GameState(
      score: score ?? this.score,
      bestScore: bestScore ?? this.bestScore,
      combo: combo ?? this.combo,
      movesLeft: movesLeft ?? this.movesLeft,
      targetScore: targetScore ?? this.targetScore,
      level: level ?? this.level,
      grid: grid ?? this.grid,
      selectedTile: clearSelected ? null : (selectedTile ?? this.selectedTile),
      hintCoords: hintCoords ?? this.hintCoords,
      isGameOver: isGameOver ?? this.isGameOver,
      isLevelCleared: isLevelCleared ?? this.isLevelCleared,
    );
  }
}

class GameController extends StateNotifier<GameState> {
  static const int rows = 7;
  static const int cols = 7;
  final Random _rng = Random();

  GameController() : super(_initialState()) {
    startLevel(1);
  }

  static GameState _initialState() {
    return const GameState(
      score: 0,
      movesLeft: 20,
      targetScore: 1000,
      level: 1,
      grid: [],
    );
  }

  void startLevel(int level) {
    final newGrid = _generateInitialGrid();
    state = GameState(
      score: 0,
      bestScore: state.bestScore,
      combo: 0,
      movesLeft: 20 + level * 2,
      targetScore: 1000 + level * 500,
      level: level,
      grid: newGrid,
      hintCoords: const {},
      isGameOver: false,
      isLevelCleared: false,
    );
  }

  void showHint() {
    if (state.isGameOver || state.isLevelCleared || state.grid.isEmpty) return;
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols; c++) {
        if (c + 1 < cols && _wouldSwapMatch(r, c, r, c + 1)) {
          state = state.copyWith(hintCoords: {'$r:$c', '$r:${c + 1}'});
          return;
        }
        if (r + 1 < rows && _wouldSwapMatch(r, c, r + 1, c)) {
          state = state.copyWith(hintCoords: {'$r:$c', '${r + 1}:$c'});
          return;
        }
      }
    }
    // Reshuffle board if no valid swaps remain
    state = state.copyWith(
      grid: _generateInitialGrid(),
      hintCoords: const {},
      clearSelected: true,
    );
  }

  bool _wouldSwapMatch(int r1, int c1, int r2, int c2) {
    final copy = List<List<GemType>>.generate(
      rows,
      (r) => List<GemType>.generate(cols, (c) => state.grid[r][c].type),
    );
    final tmp = copy[r1][c1];
    copy[r1][c1] = copy[r2][c2];
    copy[r2][c2] = tmp;

    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols - 2; c++) {
        if (copy[r][c] == copy[r][c + 1] && copy[r][c] == copy[r][c + 2]) {
          return true;
        }
      }
    }
    for (int c = 0; c < cols; c++) {
      for (int r = 0; r < rows - 2; r++) {
        if (copy[r][c] == copy[r + 1][c] && copy[r][c] == copy[r + 2][c]) {
          return true;
        }
      }
    }
    return false;
  }

  List<List<GemTile>> _generateInitialGrid() {
    return List.generate(rows, (r) {
      return List.generate(cols, (c) {
        return GemTile(row: r, col: c, type: GemType.random(_rng));
      });
    });
  }

  void onTileTapped(int r, int c) {
    if (state.isGameOver || state.isLevelCleared) return;

    final clickedTile = state.grid[r][c];

    if (state.selectedTile == null) {
      state = state.copyWith(selectedTile: clickedTile);
    } else {
      final prev = state.selectedTile!;
      final isAdjacent = (prev.row == r && (prev.col - c).abs() == 1) ||
          (prev.col == c && (prev.row - r).abs() == 1);

      if (isAdjacent) {
        _swapTiles(prev, clickedTile);
      } else {
        state = state.copyWith(selectedTile: clickedTile);
      }
    }
  }

  void _swapTiles(GemTile a, GemTile b) {
    final newGrid = List<List<GemTile>>.generate(
      rows,
      (r) => List<GemTile>.from(state.grid[r]),
    );

    // Swap types
    final tempType = newGrid[a.row][a.col].type;
    newGrid[a.row][a.col] = newGrid[a.row][a.col].copyWith(type: newGrid[b.row][b.col].type);
    newGrid[b.row][b.col] = newGrid[b.row][b.col].copyWith(type: tempType);

    final matchCount = _evaluateMatches(newGrid);
    final nextCombo = matchCount > 0 ? (state.combo + 1) : 0;
    final multiplier = nextCombo >= 3 ? 2.0 : (nextCombo == 2 ? 1.5 : 1.0);
    final earned = matchCount > 0 ? (matchCount * 100 * multiplier).round() : 10;
    final moves = state.movesLeft - 1;
    final newScore = state.score + earned;
    final newBest = newScore > state.bestScore ? newScore : state.bestScore;

    final isWin = newScore >= state.targetScore;
    final isLoss = !isWin && moves <= 0;

    state = state.copyWith(
      grid: newGrid,
      clearSelected: true,
      hintCoords: const {},
      combo: nextCombo,
      movesLeft: moves,
      score: newScore,
      bestScore: newBest,
      isLevelCleared: isWin,
      isGameOver: isLoss,
    );
  }

  int _evaluateMatches(List<List<GemTile>> grid) {
    final matched = <String>{};
    // Horizontal 3+ matches
    for (int r = 0; r < rows; r++) {
      for (int c = 0; c < cols - 2; c++) {
        final t = grid[r][c].type;
        if (t == grid[r][c + 1].type && t == grid[r][c + 2].type) {
          matched.add('$r:$c');
          matched.add('$r:${c + 1}');
          matched.add('$r:${c + 2}');
        }
      }
    }
    // Vertical 3+ matches
    for (int c = 0; c < cols; c++) {
      for (int r = 0; r < rows - 2; r++) {
        final t = grid[r][c].type;
        if (t == grid[r + 1][c].type && t == grid[r + 2][c].type) {
          matched.add('$r:$c');
          matched.add('${r + 1}:$c');
          matched.add('${r + 2}:$c');
        }
      }
    }
    for (final key in matched) {
      final parts = key.split(':');
      final mr = int.parse(parts[0]);
      final mc = int.parse(parts[1]);
      grid[mr][mc] = grid[mr][mc].copyWith(type: GemType.random(_rng));
    }
    return matched.length;
  }
}

final gameProvider = StateNotifierProvider<GameController, GameState>((ref) {
  return GameController();
});
