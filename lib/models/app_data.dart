DateTime? date(dynamic v) =>
    v == null ? null : DateTime.parse(v as String).toUtc();
String? stamp(DateTime? v) => v?.toUtc().toIso8601String();

enum Repeat { none, daily, weekly }

class Task {
  Task({
    required this.id,
    required this.title,
    this.description = '',
    this.priority = 1,
    this.due,
    this.alarm,
    this.repeat = Repeat.none,
    this.completed,
    this.nextId,
    this.alarmHandled = false,
  });
  String id, title, description;
  int priority;
  DateTime? due, alarm, completed;
  Repeat repeat;
  String? nextId;
  bool alarmHandled;
  bool get done => completed != null;
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'priority': priority,
    'due': stamp(due),
    'alarm': stamp(alarm),
    'completed': stamp(completed),
    'repeat': repeat.name,
    'nextId': nextId,
    'alarmHandled': alarmHandled,
  };
  factory Task.fromJson(Map<String, dynamic> j) => Task(
    id: j['id'],
    title: j['title'],
    description: j['description'] ?? '',
    priority: j['priority'] ?? 1,
    due: date(j['due']),
    alarm: date(j['alarm']),
    completed: date(j['completed']),
    repeat: Repeat.values.byName(j['repeat'] ?? 'none'),
    nextId: j['nextId'],
    alarmHandled: j['alarmHandled'] ?? false,
  );
}

class Note {
  Note(this.id, this.title, this.content);
  String id, title, content;
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'content': content,
  };
  factory Note.fromJson(Map<String, dynamic> j) =>
      Note(j['id'], j['title'], j['content']);
}

class FocusSession {
  FocusSession(
    this.taskId, {
    this.remaining = 1500,
    this.paused = false,
    this.recovery = false,
    this.isBreak = false,
    this.end,
  });
  String taskId;
  int remaining;
  bool paused, recovery, isBreak;
  DateTime? end;
  Map<String, dynamic> toJson() => {
    'taskId': taskId,
    'remaining': remaining,
    'paused': paused,
    'isBreak': isBreak,
    'end': stamp(end),
  };
  factory FocusSession.fromJson(Map<String, dynamic> j) => FocusSession(
    j['taskId'],
    remaining: j['remaining'],
    paused: j['paused'] ?? false,
    recovery: true,
    isBreak: j['isBreak'] ?? false,
    end: date(j['end']),
  );
}

class AppData {
  List<Task> tasks = [];
  List<Note> notes = [];
  List<String> queue = [];
  FocusSession? focus;
  Map<String, dynamic> toJson() => {
    'version': 1,
    'tasks': tasks.map((t) => t.toJson()).toList(),
    'notes': notes.map((n) => n.toJson()).toList(),
    'queue': queue,
    'focus': focus?.toJson(),
  };
  factory AppData.fromJson(Map<String, dynamic> j) {
    if (j['version'] != 1) {
      throw const FormatException('Versiune de date necunoscută');
    }
    final d = AppData();
    d.tasks = (j['tasks'] as List)
        .map((t) => Task.fromJson(Map<String, dynamic>.from(t)))
        .toList();
    d.notes = (j['notes'] as List)
        .map((n) => Note.fromJson(Map<String, dynamic>.from(n)))
        .toList();
    d.queue = List<String>.from(j['queue']);
    if (j['focus'] != null) {
      d.focus = FocusSession.fromJson(Map<String, dynamic>.from(j['focus']));
    }
    return d;
  }
  AppData();
}
