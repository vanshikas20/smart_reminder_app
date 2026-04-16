import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
FlutterLocalNotificationsPlugin();

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();

  // CRITICAL: Set your local timezone explicitly
  // Without this, tz.local defaults to UTC and your notifications fire at wrong time
  tz.setLocalLocation(tz.getLocation('Asia/Kolkata'));

  await _initNotifications();
  runApp(SmartReminderApp());
}

Future<void> _initNotifications() async {
  const AndroidInitializationSettings androidSettings =
  AndroidInitializationSettings('@mipmap/ic_launcher');

  const InitializationSettings settings =
  InitializationSettings(android: androidSettings);

  await flutterLocalNotificationsPlugin.initialize(
    settings,
    onDidReceiveNotificationResponse: (NotificationResponse response) {
      debugPrint('Notification tapped: ${response.payload}');
    },
  );

  // CRITICAL: Create the notification channel explicitly before any scheduling
  const AndroidNotificationChannel channel = AndroidNotificationChannel(
    'reminder_channel_id',
    'Reminder Notifications',
    description: 'Reminder alerts',
    importance: Importance.max,
    playSound: true,
    enableVibration: true,
  );

  final androidPlugin = flutterLocalNotificationsPlugin
      .resolvePlatformSpecificImplementation<
      AndroidFlutterLocalNotificationsPlugin>();

  await androidPlugin?.createNotificationChannel(channel);
  await androidPlugin?.requestNotificationsPermission();
  await androidPlugin?.requestExactAlarmsPermission();
}

class SmartReminderApp extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: "Smart Reminder",
      theme: ThemeData(primarySwatch: Colors.deepPurple),
      home: HomePage(),
    );
  }
}

class Reminder {
  String task;
  String displayDateTime;
  bool triggered;
  int notificationId;
  String scheduledEpoch;

  Reminder({
    required this.task,
    required this.displayDateTime,
    required this.notificationId,
    required this.scheduledEpoch,
    this.triggered = false,
  });

  Map<String, dynamic> toJson() => {
    'task': task,
    'displayDateTime': displayDateTime,
    'triggered': triggered,
    'notificationId': notificationId,
    'scheduledEpoch': scheduledEpoch,
  };

  factory Reminder.fromJson(Map<String, dynamic> json) {
    return Reminder(
      task: json['task'],
      displayDateTime: json['displayDateTime'] ?? json['dateTime'] ?? '',
      triggered: json['triggered'] ?? false,
      notificationId: json['notificationId'] ?? 0,
      scheduledEpoch: json['scheduledEpoch'] ?? '0',
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  TimeOfDay? selectedTime;
  DateTime? selectedDate;
  TextEditingController taskController = TextEditingController();
  List<Reminder> reminders = [];
  int _notificationIdCounter = 0;

  @override
  void initState() {
    super.initState();
    loadReminders();
  }


  // ─── Date Picker ─────────────────────────────────────────────────────────────
  void pickDate() async {
    final now = DateTime.now();
    DateTime? date = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: now,
      lastDate: DateTime(now.year + 2),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: const ColorScheme.light(
            primary: Colors.deepPurple,
            onPrimary: Colors.white,
            onSurface: Colors.black,
          ),
        ),
        child: child!,
      ),
    );
    if (date != null) setState(() => selectedDate = date);
  }

  // ─── Time Picker ─────────────────────────────────────────────────────────────
  void pickTime() async {
    TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );
    if (time != null) setState(() => selectedTime = time);
  }

  // ─── Schedule Notification ────────────────────────────────────────────────────
  Future<bool> _scheduleNotification(
      String task, DateTime scheduledDateTime, int notifId) async {
    try {
      // Convert DateTime -> TZDateTime using local timezone
      final tzScheduled = tz.TZDateTime.from(scheduledDateTime, tz.local);
      debugPrint('Scheduling id=$notifId at $tzScheduled | now=${tz.TZDateTime.now(tz.local)}');

      await flutterLocalNotificationsPlugin.zonedSchedule(
        notifId,
        '⏰ Reminder',
        task,
        tzScheduled,
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'reminder_channel_id',
            'Reminder Notifications',
            channelDescription: 'Reminder alerts',
            importance: Importance.max,
            priority: Priority.high,
            playSound: true,
            enableVibration: true,
            fullScreenIntent: true,
          ),
        ),
        androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        uiLocalNotificationDateInterpretation:
        UILocalNotificationDateInterpretation.absoluteTime,
      );
      return true;
    } catch (e) {
      debugPrint('Schedule error: $e');
      return false;
    }
  }

  // ─── Add Reminder ─────────────────────────────────────────────────────────────
  void addReminder() async {
    if (taskController.text.trim().isEmpty) {
      _showSnack("Please enter a task!", Colors.redAccent);
      return;
    }
    if (selectedDate == null) {
      _showSnack("Please pick a date!", Colors.redAccent);
      return;
    }
    if (selectedTime == null) {
      _showSnack("Please pick a time!", Colors.redAccent);
      return;
    }

    final scheduledDateTime = DateTime(
      selectedDate!.year,
      selectedDate!.month,
      selectedDate!.day,
      selectedTime!.hour,
      selectedTime!.minute,
    );

    if (scheduledDateTime.isBefore(DateTime.now())) {
      _showSnack("⚠️ That time has already passed! Pick a future time.", Colors.orangeAccent);
      return;
    }

    _notificationIdCounter++;
    final notifId = _notificationIdCounter;
    final displayStr = "${_formatDate(selectedDate!)} at ${selectedTime!.format(context)}";

    final success = await _scheduleNotification(
        taskController.text.trim(), scheduledDateTime, notifId);

    if (!success) {
      _showSnack(
        "❌ Could not schedule notification.\nGo to Settings → Apps → Special app access → Alarms & reminders → Allow this app",
        Colors.red,
        duration: 6,
      );
      _notificationIdCounter--; // rollback
      return;
    }

    setState(() {
      reminders.add(Reminder(
        task: taskController.text.trim(),
        displayDateTime: displayStr,
        notificationId: notifId,
        scheduledEpoch: scheduledDateTime.millisecondsSinceEpoch.toString(),
      ));
      taskController.clear();
      selectedTime = null;
      selectedDate = null;
    });

    saveReminders();
    _showSnack("Reminder set for $displayStr", Colors.green);
  }

  // ─── Delete ───────────────────────────────────────────────────────────────────
  void deleteReminder(int index) async {
    await flutterLocalNotificationsPlugin.cancel(reminders[index].notificationId);
    setState(() => reminders.removeAt(index));
    saveReminders();
  }

  // ─── Persistence ──────────────────────────────────────────────────────────────
  void saveReminders() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
        'reminders', reminders.map((r) => jsonEncode(r.toJson())).toList());
    await prefs.setInt('notif_counter', _notificationIdCounter);
  }

  void loadReminders() async {
    final prefs = await SharedPreferences.getInstance();
    _notificationIdCounter = prefs.getInt('notif_counter') ?? 0;
    final data = prefs.getStringList('reminders');
    if (data != null) {
      setState(() {
        reminders =
            data.map((item) => Reminder.fromJson(jsonDecode(item))).toList();
      });
    }
  }

  //Helpers
  String _formatDate(DateTime d) =>
      "${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}";

  void _showSnack(String msg, Color color, {int duration = 3}) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: color,
      duration: Duration(seconds: duration),
    ));
  }

  // UI
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Smart Reminder"),
        centerTitle: true,
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            // Task input
            TextField(
              controller: taskController,
              decoration: InputDecoration(
                hintText: "Enter your task...",
                prefixIcon: const Icon(Icons.edit),
                filled: true,
                fillColor: Colors.grey[200],
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),

            const SizedBox(height: 12),

            // Date + Time Row
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: pickDate,
                    icon: const Icon(Icons.calendar_today, size: 18),
                    label: Text(
                      selectedDate == null ? "Pick Date" : _formatDate(selectedDate!),
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: selectedDate == null
                          ? Colors.lightGreen.shade100
                          : Colors.lightGreenAccent,
                      foregroundColor: Colors.black87,
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: pickTime,
                    icon: const Icon(Icons.access_time, size: 18),
                    label: Text(
                      selectedTime == null ? "Pick Time" : selectedTime!.format(context),
                      overflow: TextOverflow.ellipsis,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: selectedTime == null
                          ? Colors.lightBlue.shade100
                          : Colors.lightBlueAccent,
                      foregroundColor: Colors.black87,
                      minimumSize: const Size(0, 50),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            // Add Reminder Button
            ElevatedButton.icon(
              onPressed: addReminder,
              icon: const Icon(Icons.add_alarm),
              label: const Text("Add Reminder",
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                minimumSize: const Size(double.infinity, 52),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
            ),

            const SizedBox(height: 20),

            // List header
            if (reminders.isNotEmpty)
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  "${reminders.length} Reminder${reminders.length > 1 ? 's' : ''}",
                  style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 15,
                      color: Colors.deepPurple),
                ),
              ),

            const SizedBox(height: 6),

            // Reminders list
            Expanded(
              child: reminders.isEmpty
                  ? Center(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.notifications_none,
                        size: 64, color: Colors.grey[300]),
                    const SizedBox(height: 10),
                    Text("No reminders yet",
                        style: TextStyle(
                            color: Colors.grey[400], fontSize: 16)),
                  ],
                ),
              )
                  : ListView.builder(
                itemCount: reminders.length,
                itemBuilder: (context, index) {
                  return Card(
                    elevation: 3,
                    margin: const EdgeInsets.symmetric(vertical: 5),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: Colors.deepPurple.shade50,
                        child: const Icon(Icons.alarm,
                            color: Colors.deepPurple),
                      ),
                      title: Text(reminders[index].task,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        "📅 ${reminders[index].displayDateTime}",
                        style: TextStyle(color: Colors.grey[600]),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline,
                            color: Colors.red),
                        onPressed: () => deleteReminder(index),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}