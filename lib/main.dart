import 'package:flutter/material.dart';
import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart' as p;

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const MyJournalApp());
}

class MyJournalApp extends StatelessWidget {
  const MyJournalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'My Journal',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.deepPurple,
        ),
        useMaterial3: true,
      ),
      home: const JournalScreen(),
    );
  }
}

// ================= DATABASE =================

class DatabaseHelper {
  static final DatabaseHelper instance = DatabaseHelper._init();
  static Database? _database;

  DatabaseHelper._init();

  Future<Database> get database async {
    if (_database != null) return _database!;

    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'my_journal.db');

    _database = await openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE journal_entries (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            title TEXT NOT NULL,
            content TEXT NOT NULL,
            mood TEXT NOT NULL,
            created_at TEXT NOT NULL,
            updated_at TEXT NOT NULL,
            is_favorite INTEGER DEFAULT 0,
            word_count INTEGER DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE tags (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            color TEXT,
            created_at TEXT NOT NULL
          )
        ''');

        await db.execute('''
          CREATE TABLE entry_tags (
            entry_id INTEGER,
            tag_id INTEGER,
            PRIMARY KEY (entry_id, tag_id),
            FOREIGN KEY (entry_id) REFERENCES journal_entries(id),
            FOREIGN KEY (tag_id) REFERENCES tags(id)
          )
        ''');

        await db.execute(
          'CREATE INDEX idx_created_at ON journal_entries(created_at)',
        );

        await db.execute(
          'CREATE INDEX idx_mood ON journal_entries(mood)',
        );

        await db.execute(
          'CREATE INDEX idx_tag_name ON tags(name)',
        );
      },
    );

    return _database!;
  }

  Future<List<Map<String, dynamic>>> getEntries({
    String search = '',
    String mood = 'Усі',
  }) async {
    final db = await database;

    String where = '1=1';
    List<dynamic> args = [];

    if (search.isNotEmpty) {
      where += ' AND (title LIKE ? OR content LIKE ?)';
      args.add('%$search%');
      args.add('%$search%');
    }

    if (mood != 'Усі') {
      where += ' AND mood = ?';
      args.add(mood);
    }

    return db.query(
      'journal_entries',
      where: where,
      whereArgs: args,
      orderBy: 'created_at DESC',
    );
  }

  Future<int> addEntry(
    String title,
    String content,
    String mood,
  ) async {
    final db = await database;
    final now = DateTime.now().toIso8601String();

    return db.insert('journal_entries', {
      'title': title,
      'content': content,
      'mood': mood,
      'created_at': now,
      'updated_at': now,
      'is_favorite': 0,
      'word_count': content.trim().isEmpty
          ? 0
          : content.trim().split(RegExp(r'\s+')).length,
    });
  }

  Future<int> updateEntry(
    int id,
    String title,
    String content,
    String mood,
  ) async {
    final db = await database;

    return db.update(
      'journal_entries',
      {
        'title': title,
        'content': content,
        'mood': mood,
        'updated_at': DateTime.now().toIso8601String(),
        'word_count': content.trim().isEmpty
            ? 0
            : content.trim().split(RegExp(r'\s+')).length,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteEntry(int id) async {
    final db = await database;

    await db.transaction((txn) async {
      await txn.delete(
        'entry_tags',
        where: 'entry_id = ?',
        whereArgs: [id],
      );

      await txn.delete(
        'journal_entries',
        where: 'id = ?',
        whereArgs: [id],
      );
    });
  }

  Future<void> toggleFavorite(int id, int value) async {
    final db = await database;

    await db.update(
      'journal_entries',
      {'is_favorite': value == 1 ? 0 : 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<List<Map<String, dynamic>>> getStatistics() async {
    final db = await database;

    return db.rawQuery('''
      SELECT mood, COUNT(*) as total
      FROM journal_entries
      GROUP BY mood
    ''');
  }

  Future<int> getTotalEntries() async {
    final db = await database;
    final result = await db.rawQuery(
      'SELECT COUNT(*) as total FROM journal_entries',
    );
    return result.first['total'] as int;
  }
}

// ================= MAIN SCREEN =================

class JournalScreen extends StatefulWidget {
  const JournalScreen({super.key});

  @override
  State<JournalScreen> createState() => _JournalScreenState();
}

class _JournalScreenState extends State<JournalScreen> {
  List<Map<String, dynamic>> entries = [];
  String search = '';
  String selectedMood = 'Усі';
  bool loading = true;

  final moods = ['Усі', 'Щасливий', 'Спокійний', 'Сумний', 'Злий', 'Втомлений'];

  @override
  void initState() {
    super.initState();
    loadEntries();
  }

  Future<void> loadEntries() async {
    final result = await DatabaseHelper.instance.getEntries(
      search: search,
      mood: selectedMood,
    );

    if (!mounted) return;

    setState(() {
      entries = result;
      loading = false;
    });
  }

  String moodEmoji(String mood) {
    switch (mood) {
      case 'Щасливий':
        return '😊';
      case 'Спокійний':
        return '😌';
      case 'Сумний':
        return '😔';
      case 'Злий':
        return '😡';
      case 'Втомлений':
        return '😴';
      default:
        return '🙂';
    }
  }

  String formatDate(String value) {
    final date = DateTime.parse(value);
    return '${date.day.toString().padLeft(2, '0')}.'
        '${date.month.toString().padLeft(2, '0')}.'
        '${date.year}';
  }

  Future<void> openEntry({Map<String, dynamic>? entry}) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EntryScreen(entry: entry),
      ),
    );

    loadEntries();
  }

  Future<void> showStatistics() async {
    final statistics =
        await DatabaseHelper.instance.getStatistics();
    final total = await DatabaseHelper.instance.getTotalEntries();

    if (!mounted) return;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Статистика щоденника'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Усього записів: $total',
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 15),
            ...statistics.map((item) {
              return ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(item['mood'].toString()),
                trailing: Text(
                  item['total'].toString(),
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
              );
            }),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрити'),
          ),
        ],
      ),
    );
  }

  Future<void> confirmDelete(int id) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Видалити запис?'),
        content: const Text('Цю дію неможливо скасувати.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Видалити'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await DatabaseHelper.instance.deleteEntry(id);
      loadEntries();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'My Journal 📔',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: showStatistics,
            icon: const Icon(Icons.bar_chart),
            tooltip: 'Статистика',
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Пошук записів...',
                prefixIcon: const Icon(Icons.search),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(15),
                ),
              ),
              onChanged: (value) {
                search = value;
                loadEntries();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DropdownButtonFormField<String>(
              value: selectedMood,
              decoration: const InputDecoration(
                labelText: 'Фільтр за настроєм',
                border: OutlineInputBorder(),
              ),
              items: moods.map((mood) {
                return DropdownMenuItem(
                  value: mood,
                  child: Text(mood),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  selectedMood = value;
                  loadEntries();
                }
              },
            ),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: loading
                ? const Center(child: CircularProgressIndicator())
                : entries.isEmpty
                    ? const Center(
                        child: Text(
                          'Записів поки немає.\nСтвори свій перший запис!',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 17),
                        ),
                      )
                    : ListView.builder(
                        itemCount: entries.length,
                        itemBuilder: (context, index) {
                          final entry = entries[index];
                          final favorite =
                              entry['is_favorite'] == 1;

                          return Card(
                            margin: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            child: ListTile(
                              leading: CircleAvatar(
                                child: Text(
                                  moodEmoji(entry['mood']),
                                  style: const TextStyle(fontSize: 22),
                                ),
                              ),
                              title: Text(
                                entry['title'],
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Column(
                                crossAxisAlignment:
                                    CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    entry['content'],
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 5),
                                  Text(
                                    '${formatDate(entry['created_at'])} · '
                                    '${entry['word_count']} слів',
                                    style: const TextStyle(fontSize: 12),
                                  ),
                                ],
                              ),
                              trailing: PopupMenuButton<String>(
                                onSelected: (value) async {
                                  if (value == 'edit') {
                                    openEntry(entry: entry);
                                  } else if (value == 'delete') {
                                    confirmDelete(entry['id']);
                                  } else if (value == 'favorite') {
                                    await DatabaseHelper.instance
                                        .toggleFavorite(
                                      entry['id'],
                                      entry['is_favorite'],
                                    );
                                    loadEntries();
                                  }
                                },
                                itemBuilder: (context) => [
                                  const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Редагувати'),
                                  ),
                                  PopupMenuItem(
                                    value: 'favorite',
                                    child: Text(
                                      favorite
                                          ? 'Прибрати з обраного'
                                          : 'Додати в обране',
                                    ),
                                  ),
                                  const PopupMenuItem(
                                    value: 'delete',
                                    child: Text('Видалити'),
                                  ),
                                ],
                                child: Icon(
                                  favorite
                                      ? Icons.star
                                      : Icons.more_vert,
                                  color: favorite
                                      ? Colors.amber
                                      : null,
                                ),
                              ),
                              onTap: () => openEntry(entry: entry),
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openEntry(),
        icon: const Icon(Icons.add),
        label: const Text('Новий запис'),
      ),
    );
  }
}

// ================= ENTRY FORM =================

class EntryScreen extends StatefulWidget {
  final Map<String, dynamic>? entry;

  const EntryScreen({super.key, this.entry});

  @override
  State<EntryScreen> createState() => _EntryScreenState();
}

class _EntryScreenState extends State<EntryScreen> {
  final titleController = TextEditingController();
  final contentController = TextEditingController();

  String selectedMood = 'Щасливий';
  final moods = [
    'Щасливий',
    'Спокійний',
    'Сумний',
    'Злий',
    'Втомлений',
  ];

  @override
  void initState() {
    super.initState();

    if (widget.entry != null) {
      titleController.text = widget.entry!['title'];
      contentController.text = widget.entry!['content'];
      selectedMood = widget.entry!['mood'];
    }
  }

  Future<void> saveEntry() async {
    final title = titleController.text.trim();
    final content = contentController.text.trim();

    if (title.isEmpty || content.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Заповни заголовок і текст запису'),
        ),
      );
      return;
    }

    if (widget.entry == null) {
      await DatabaseHelper.instance.addEntry(
        title,
        content,
        selectedMood,
      );
    } else {
      await DatabaseHelper.instance.updateEntry(
        widget.entry!['id'],
        title,
        content,
        selectedMood,
      );
    }

    if (!mounted) return;
    Navigator.pop(context);
  }

  @override
  void dispose() {
    titleController.dispose();
    contentController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isEditing = widget.entry != null;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          isEditing ? 'Редагувати запис' : 'Новий запис',
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            TextField(
              controller: titleController,
              decoration: const InputDecoration(
                labelText: 'Заголовок',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.title),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              value: selectedMood,
              decoration: const InputDecoration(
                labelText: 'Мій настрій',
                border: OutlineInputBorder(),
              ),
              items: moods.map((mood) {
                return DropdownMenuItem(
                  value: mood,
                  child: Text(mood),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    selectedMood = value;
                  });
                }
              },
            ),
            const SizedBox(height: 16),
            Expanded(
              child: TextField(
                controller: contentController,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                decoration: const InputDecoration(
                  labelText: 'Текст запису',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: saveEntry,
                icon: const Icon(Icons.save),
                label: Text(
                  isEditing ? 'Зберегти зміни' : 'Створити запис',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}