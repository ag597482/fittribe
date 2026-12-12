import 'package:flutter/foundation.dart';

bool validPhone(String value) => RegExp(r'^[6-9]\d{9}$').hasMatch(value);
DateTime get istNow =>
    DateTime.now().toUtc().add(const Duration(hours: 5, minutes: 30));
String stamp(DateTime d) =>
    '${d.day} ${const ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][d.month - 1]} ${d.year}, ${d.hour % 12 == 0 ? 12 : d.hour % 12}:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'} IST';

class Habit {
  Habit(
    this.id,
    this.name, {
    this.numeric = false,
    this.target = 1,
    this.unit = '',
    this.total = 0,
    this.days = const [0, 1, 2, 3, 4, 5, 6],
    this.reminder = false,
    this.time = '8:00 AM',
    this.archived = false,
    this.streak = 0,
  });
  final String id;
  String name, unit, time;
  bool numeric, reminder, archived;
  double target, total;
  List<int> days;
  int streak;
  bool get complete => total >= target;
}

class Exercise {
  const Exercise(
    this.id,
    this.name,
    this.equipment,
    this.muscle,
    this.difficulty,
    this.tracking,
    this.instructions,
  );
  final String id, name, equipment, muscle, difficulty, tracking;
  final List<String> instructions;
}

const exercises = [
  Exercise(
    'squat',
    'Bodyweight squat',
    'Bodyweight',
    'Legs',
    'Beginner',
    'reps',
    [
      'Stand with feet shoulder-width apart.',
      'Bend your knees and sit your hips back.',
      'Keep your chest lifted and stand up steadily.',
    ],
  ),
  Exercise(
    'press',
    'Dumbbell shoulder press',
    'Dumbbells',
    'Shoulders',
    'Intermediate',
    'load',
    [
      'Hold dumbbells at shoulder height, palms forward.',
      'Brace your core and press upward without arching.',
      'Lower slowly to shoulder height.',
    ],
  ),
  Exercise('plank', 'Plank', 'Mat', 'Core', 'Beginner', 'duration', [
    'Place your forearms on the mat, elbows below shoulders.',
    'Extend your legs and keep your body in a straight line.',
    'Breathe steadily and stop if your form breaks.',
  ]),
  Exercise(
    'lunge',
    'Walking lunge',
    'Bodyweight',
    'Legs',
    'Intermediate',
    'reps',
    [
      'Stand tall with feet hip-width apart.',
      'Step forward and lower both knees comfortably.',
      'Push through the front foot and step into the next lunge.',
    ],
  ),
];
Exercise exerciseById(String id) => exercises.firstWhere((e) => e.id == id);

class WorkoutSet {
  WorkoutSet(
    this.exerciseId, {
    this.load = 8,
    this.reps = 10,
    this.seconds = 30,
    this.completed = false,
  });
  final String exerciseId;
  double load;
  int reps, seconds;
  bool completed;
  WorkoutSet copy() => WorkoutSet(
    exerciseId,
    load: load,
    reps: reps,
    seconds: seconds,
    completed: completed,
  );
}

class Workout {
  Workout(this.id, this.date, this.minutes, Iterable<WorkoutSet> sets)
    : sets = List.unmodifiable(sets.map((s) => s.copy()));
  final String id;
  final DateTime date;
  final int minutes;
  final List<WorkoutSet> sets;
}

class Summary {
  Summary({
    required this.id,
    required this.week,
    required this.generatedAt,
    this.savedAt,
    required this.habitPercent,
    required this.workoutCount,
    required this.minutes,
    required this.activeDays,
    required Map<String, String> metrics,
  }) : metrics = Map.unmodifiable(metrics);
  final String id, week;
  final DateTime generatedAt;
  final DateTime? savedAt;
  final int habitPercent, workoutCount, minutes, activeDays;
  final Map<String, String> metrics;
  Summary save(DateTime at) => Summary(
    id: id,
    week: week,
    generatedAt: generatedAt,
    savedAt: at,
    habitPercent: habitPercent,
    workoutCount: workoutCount,
    minutes: minutes,
    activeDays: activeDays,
    metrics: metrics,
  );
}

class Peer {
  Peer(
    this.id,
    this.name, {
    this.incoming = false,
    this.accepted = true,
    this.blocked = false,
  });
  final String id, name;
  bool incoming, accepted, blocked;
  List<bool> sharing = [false, false, false];
  // Permissions granted by the peer, independent of the current user's choices.
  List<bool> received = [false, false, false];
}

class AdminExercise {
  AdminExercise(
    this.id,
    this.name, {
    this.equipment = 'Dumbbells',
    this.muscle = 'Shoulders',
    this.difficulty = 'Intermediate',
    this.tracking = 'Load and reps',
    this.instructions = 'Hold dumbbells at shoulder height.\nPress upward with a steady core.\nLower with control.',
    this.status = 'Draft',
    this.approvedImage = false,
    this.imageBytes,
    this.imageAsset,
    this.artworkId = 'press',
  });
  final String id;
  String name, equipment, muscle, difficulty, tracking, instructions, status;
  bool approvedImage;
  Uint8List? imageBytes;
  String? imageAsset;
  String artworkId;
  AdminExercise copy() => AdminExercise(
    id,
    name,
    equipment: equipment,
    muscle: muscle,
    difficulty: difficulty,
    tracking: tracking,
    instructions: instructions,
    status: status,
    approvedImage: approvedImage,
    imageBytes: imageBytes,
    imageAsset: imageAsset,
    artworkId: artworkId,
  );
}

class ImageJob {
  ImageJob(
    this.id,
    this.exercise,
    this.status, {
    this.feedback = '',
    this.exerciseId = 'a1',
    this.artworkId = 'press',
    this.imageAsset,
    this.prompt = 'Clear fitness illustration on a neutral warm cream background. An Indian adult demonstrates a seated dumbbell shoulder press. Show the complete posture, dumbbells, hands and bench clearly, with calm sage and forest green accents.',
    this.style = 'Clear fitness illustration',
    this.aspectRatio = '16:9 Landscape',
  });
  final String id, exercise, exerciseId, artworkId, prompt, style, aspectRatio;
  final String? imageAsset;
  String status, feedback;
}

class HealthState extends ChangeNotifier {
  bool get extendedFeatures => true;
  HealthState({this.isPreview = false}) {
    if (!isPreview) {
      habits.clear();
      tracked.clear();
      peers.clear();
      adminExercises.clear();
      jobs.clear();
      displayName = "";
      maskedPhone = "";
      return;
    }
    peers.first.received = [true, true, false];
    workouts.addAll([
      Workout('w1', DateTime.utc(2026, 10, 27, 7), 35, [
        WorkoutSet('press', load: 6, reps: 10, completed: true),
        WorkoutSet('plank', seconds: 30, completed: true),
      ]),
      Workout('w2', DateTime.utc(2026, 10, 29, 7), 35, [
        WorkoutSet('press', load: 8, reps: 8, completed: true),
        WorkoutSet('plank', seconds: 40, completed: true),
      ]),
      Workout('w3', DateTime.utc(2026, 11, 1, 7), 40, [
        WorkoutSet('press', load: 8, reps: 10, completed: true),
        WorkoutSet('plank', seconds: 45, completed: true),
      ]),
    ]);
    for (var i = 0; i < 2; i++) {
      summaries.add(
        Summary(
          id: 'seed$i',
          week: summaryWeek,
          generatedAt: DateTime.utc(2026, 11, 2 + i, 19, 30),
          savedAt: DateTime.utc(2026, 11, 2 + i, 19, 35),
          habitPercent: 75,
          workoutCount: 3,
          minutes: 110,
          activeDays: 5,
          metrics: {
            'Shoulder press': '8 kg × ${i == 0 ? 8 : 10} reps',
            'Plank': '${i == 0 ? 40 : 45} seconds / workout',
          },
        ),
      );
    }
  }
  HealthState.preview() : this(isPreview: true);
  final bool isPreview;
  String route = 'login';
  final List<String> _history = [];
  bool signedIn = false, admin = false, requiresPasswordChange = false;
  String displayName = 'Arjun', maskedPhone = '+91 98••• ••210';
  String selectedHabitId = 'water',
      selectedExerciseId = 'press',
      selectedPeerId = 'riya';
  String selectedSummaryId = 'seed1',
      selectedWorkoutId = 'w3',
      selectedAdminId = 'a1',
      selectedJobId = 'j3';
  String summaryWeek = '26 Oct – 1 Nov 2026 · IST';
  Summary? preview;
  final habits = <Habit>[
    Habit(
      'walk',
      'Morning walk',
      total: 1,
      streak: 7,
      reminder: true,
      time: '7:00 AM',
    ),
    Habit('stretch', 'Stretching', streak: 3),
    Habit(
      'water',
      'Drink water',
      numeric: true,
      target: 2000,
      unit: 'mL',
      total: 1200,
      reminder: true,
      streak: 5,
    ),
    Habit('read', 'Read 10 minutes', total: 1, streak: 12),
  ];
  final Set<String> tracked = {'press', 'plank'};
  final List<Workout> workouts = [];
  final List<WorkoutSet> draftSets = [];
  DateTime? workoutStarted;
  final List<Summary> summaries = [];
  final peers = [
    Peer('riya', 'Riya'),
    Peer('kabir', 'Kabir'),
    Peer('meera', 'Meera', incoming: true, accepted: false),
  ];
  final adminExercises = [
    AdminExercise(
      'a1',
      'Dumbbell shoulder press',
      instructions: exerciseById('press').instructions.join('\n'),
      artworkId: 'press',
      status: 'Published',
      approvedImage: true,
    ),
    AdminExercise(
      'a2',
      'Bodyweight squat',
      instructions: exerciseById('squat').instructions.join('\n'),
      artworkId: 'squat',
      equipment: 'Bodyweight',
      muscle: 'Legs',
      difficulty: 'Beginner',
      tracking: 'Reps',
      status: 'Published',
      approvedImage: true,
    ),
    AdminExercise(
      'a3',
      'Plank',
      instructions: exerciseById('plank').instructions.join('\n'),
      artworkId: 'plank',
      equipment: 'Mat',
      muscle: 'Core',
      difficulty: 'Beginner',
      tracking: 'Duration',
    ),
    AdminExercise(
      'a4',
      'Walking lunge',
      instructions: exerciseById('lunge').instructions.join('\n'),
      artworkId: 'lunge',
      equipment: 'Bodyweight',
      muscle: 'Legs',
      status: 'Archived',
    ),
  ];
  final jobs = [
    ImageJob(
      'j1',
      'Bodyweight squat',
      'Queued',
      exerciseId: 'a2',
      artworkId: 'squat',
    ),
    ImageJob('j2', 'Plank', 'Generating', exerciseId: 'a3', artworkId: 'plank'),
    ImageJob(
      'j3',
      'Dumbbell shoulder press',
      'Ready for review',
      imageAsset: 'assets/stitch_images/de58342e48d7fe79.png',
    ),
    ImageJob(
      'j4',
      'Walking lunge',
      'Failed',
      exerciseId: 'a4',
      artworkId: 'lunge',
      feedback:
          'The sample job could not complete. Try again or upload an image.',
    ),
  ];
  final Map<String, AdminExercise> adminDrafts = {};
  String reportStatus = 'Pending';
  bool accountRestricted = false, resetRequested = false;
  List<Habit> get todayHabits => habits
      .where((h) => !h.archived && h.days.contains(istNow.weekday - 1))
      .toList();
  int get completedHabits => todayHabits.where((h) => h.complete).length;
  Habit get selectedHabit => habits.firstWhere((h) => h.id == selectedHabitId);
  Exercise get selectedExercise => exerciseById(selectedExerciseId);
  Peer get selectedPeer => peers.firstWhere((p) => p.id == selectedPeerId);
  AdminExercise get selectedAdminExercise =>
      adminDrafts[selectedAdminId] ??
      adminExercises.firstWhere((e) => e.id == selectedAdminId);
  List<AdminExercise> get catalogExercises => adminExercises
      .map((e) => e.status == 'Draft' ? (adminDrafts[e.id] ?? e) : e)
      .toList();
  void saveAdminDraft(AdminExercise draft) {
    draft.status = 'Draft';
    adminDrafts[draft.id] = draft;
    notifyListeners();
  }

  void publishAdminDraft() {
    final draft = selectedAdminExercise.copy()..status = 'Published';
    final index = adminExercises.indexWhere((e) => e.id == draft.id);
    adminExercises[index] = draft;
    adminDrafts.remove(draft.id);
    notifyListeners();
  }

  ImageJob get selectedJob => jobs.firstWhere((j) => j.id == selectedJobId);
  Summary get selectedSummary =>
      summaries.firstWhere((s) => s.id == selectedSummaryId);
  Workout get selectedWorkout =>
      workouts.firstWhere((w) => w.id == selectedWorkoutId);
  bool approveImageJob() {
    final job = selectedJob;
    if (job.status != 'Ready for review') return false;
    selectedAdminId = job.exerciseId;
    saveAdminDraft(
      selectedAdminExercise.copy()
        ..approvedImage = true
        ..artworkId = job.artworkId
        ..imageBytes = null
        ..imageAsset = job.imageAsset,
    );
    job.status = 'Approved';
    notifyListeners();
    return true;
  }

  void changed() => notifyListeners();
  static const authRoutes = {
    'login',
    'signup',
    'recovery',
    'temporary',
    'admin-login',
  };
  bool get hasSelectedConnection =>
      peers.any((p) => p.id == selectedPeerId && p.accepted && !p.blocked);
  String _guardPeerRoute(String next) =>
      (next == 'peer-progress' || next == 'sharing') && !hasSelectedConnection
      ? 'peers'
      : next;
  void disconnectPeer(Peer peer, {bool block = false}) {
    peer.sharing = [false, false, false];
    peer.received = [false, false, false];
    if (block) {
      peer.blocked = true;
      peer.accepted = false;
    } else {
      peers.remove(peer);
    }
    _history.removeWhere((r) => r == 'peer-progress' || r == 'sharing');
    route = 'peers';
    notifyListeners();
  }

  void go(String next) {
    next = _guardPeerRoute(next);
    if (requiresPasswordChange && !admin) {
      route = 'temporary';
      notifyListeners();
      return;
    }
    if (!signedIn && !authRoutes.contains(next)) {
      route = 'login';
      notifyListeners();
      return;
    }
    if (next.startsWith('admin-') && next != 'admin-login' && !admin) return;
    if (next != route) {
      _history.add(route);
      route = next;
    }
    notifyListeners();
  }

  void back() {
    if (requiresPasswordChange && !admin) {
      route = 'temporary';
    } else if (_history.isNotEmpty) {
      route = _guardPeerRoute(_history.removeLast());
    } else {
      route = admin
          ? 'admin-catalog'
          : signedIn
          ? 'today'
          : 'login';
    }
    notifyListeners();
  }

  void enterPreview({bool asAdmin = false}) {
    if (!isPreview) return;
    signedIn = true;
    admin = asAdmin;
    _history.clear();
    route = asAdmin
        ? 'admin-catalog'
        : requiresPasswordChange
        ? 'temporary'
        : 'today';
    notifyListeners();
  }

  void logout() {
    signedIn = false;
    admin = false;
    route = 'login';
    _history.clear();
    notifyListeners();
  }

  void requirePasswordChange() {
    requiresPasswordChange = true;
    _history.clear();
    route = 'temporary';
    notifyListeners();
  }

  void completePasswordChange() {
    requiresPasswordChange = false;
    signedIn = true;
    admin = false;
    _history.clear();
    route = 'today';
    notifyListeners();
  }

  void toggleHabit(Habit h) {
    h.total = h.complete ? 0 : h.target;
    notifyListeners();
  }

  void saveHabit(Habit h) {
    final index = habits.indexWhere((x) => x.id == h.id);
    if (index < 0) {
      habits.add(h);
    } else {
      habits[index] = h;
    }
    selectedHabitId = h.id;
    go('habit-detail');
  }

  void setTracked(String id, bool value) {
    value ? tracked.add(id) : tracked.remove(id);
    notifyListeners();
  }

  void startWorkout({String? exerciseId}) {
    if (draftSets.isEmpty) {
      workoutStarted = DateTime.now();
      addExerciseToWorkout(exerciseId ?? 'press');
    }
    go('workout');
  }

  void addExerciseToWorkout(String id) {
    draftSets.add(WorkoutSet(id));
    draftSets.add(WorkoutSet(id, reps: 9));
    workoutStarted ??= DateTime.now();
    notifyListeners();
  }

  bool finishWorkout() {
    final completed = draftSets.where((s) => s.completed).toList();
    if (completed.isEmpty) return false;
    final id = 'w${DateTime.now().microsecondsSinceEpoch}';
    final elapsed = workoutStarted == null
        ? 1
        : DateTime.now().difference(workoutStarted!).inMinutes.clamp(1, 1440);
    workouts.add(Workout(id, istNow, elapsed, completed));
    selectedWorkoutId = id;
    draftSets.clear();
    workoutStarted = null;
    go('workout-saved');
    return true;
  }

  void discardWorkout() {
    draftSets.clear();
    workoutStarted = null;
    go('today');
  }

  void generateSummary() {
    final current = summaryWeek.startsWith('2 Nov');
    final start = DateTime.utc(2026, current ? 11 : 10, current ? 2 : 26);
    final end = start.add(const Duration(days: 7));
    final logs = workouts
        .where((w) => !w.date.isBefore(start) && w.date.isBefore(end))
        .toList();
    final metrics = <String, String>{};
    for (final id in tracked) {
      final sets = logs
          .expand((w) => w.sets)
          .where((s) => s.exerciseId == id)
          .toList();
      if (sets.isEmpty) {
        metrics[exerciseById(id).name] = 'No completed sets';
        continue;
      }
      if (exerciseById(id).tracking == 'duration') {
        metrics[exerciseById(id).name] =
            '${sets.fold<int>(0, (sum, s) => sum + s.seconds)} seconds total';
      } else if (exerciseById(id).tracking == 'load') {
        sets.sort(
          (a, b) => a.load == b.load
              ? b.reps.compareTo(a.reps)
              : b.load.compareTo(a.load),
        );
        metrics[exerciseById(id).name] =
            '${sets.first.load.toStringAsFixed(sets.first.load % 1 == 0 ? 0 : 1)} kg × ${sets.first.reps} reps';
      } else {
        metrics[exerciseById(id).name] =
            '${sets.fold<int>(0, (sum, s) => sum + s.reps)} reps total';
      }
    }
    preview = Summary(
      id: 's${DateTime.now().microsecondsSinceEpoch}',
      week: summaryWeek,
      generatedAt: istNow,
      habitPercent: current
          ? (todayHabits.isEmpty
                ? 0
                : completedHabits * 100 ~/ todayHabits.length)
          : 75,
      workoutCount: logs.length,
      minutes: logs.fold(0, (sum, w) => sum + w.minutes),
      activeDays: current
          ? logs.map((w) => '${w.date.month}-${w.date.day}').toSet().length
          : 5,
      metrics: metrics,
    );
    go('summary-preview');
  }

  Summary saveSummary() {
    final saved = preview!.save(istNow);
    if (!summaries.any((s) => s.id == saved.id)) summaries.add(saved);
    selectedSummaryId = saved.id;
    go('saved-summary');
    return saved;
  }

  void updateSharing(String id, List<bool> values) {
    final matches = peers.where((p) => p.id == id && p.accepted && !p.blocked);
    if (matches.isEmpty) return;
    matches.first.sharing = List.of(values);
    notifyListeners();
  }
}
