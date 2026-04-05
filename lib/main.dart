import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  tz.initializeTimeZones();
  runApp(SmartReminderApp());
}

final FlutterLocalNotificationsPlugin flutterLocalNotificationsPlugin =
FlutterLocalNotificationsPlugin();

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
  String time;
  bool triggered; // ✅ NEW

  Reminder({
    required this.task,
    required this.time,
    this.triggered = false,
  });

  Map<String, dynamic> toJson() => {
    'task': task,
    'time': time,
    'triggered': triggered,
  };

  factory Reminder.fromJson(Map<String, dynamic> json) {
    return Reminder(
      task: json['task'],
      time: json['time'],
      triggered: json['triggered'] ?? false,
    );
  }
}

class HomePage extends StatefulWidget {
  @override
  _HomePageState createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  TimeOfDay? selectedTime;
  TextEditingController taskController = TextEditingController();
  List<Reminder> reminders = [];
  Timer? timer;

  @override
  void initState() {
    super.initState();
    initNotifications();
    loadReminders();
    startTimer();
  }

  void initNotifications() async {
    const AndroidInitializationSettings androidSettings =
    AndroidInitializationSettings('@mipmap/ic_launcher');

    const InitializationSettings settings =
    InitializationSettings(android: androidSettings);

    await flutterLocalNotificationsPlugin.initialize(settings);

    final androidPlugin = flutterLocalNotificationsPlugin
        .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();

    await androidPlugin?.requestNotificationsPermission();
  }

  Future<void> scheduleNotification(String task, TimeOfDay time) async {
    final now = DateTime.now();

    DateTime scheduledDate = DateTime(
        now.year, now.month, now.day, time.hour, time.minute);

    if (scheduledDate.isBefore(now)) {
      scheduledDate = scheduledDate.add(Duration(days: 1));
    }

    await flutterLocalNotificationsPlugin.zonedSchedule(
      DateTime.now().millisecondsSinceEpoch ~/ 1000,
      "Reminder",
      task,
      tz.TZDateTime.from(scheduledDate, tz.local),
      const NotificationDetails(
        android: AndroidNotificationDetails(
          'reminder_channel_id',
          'Reminder Notifications',
          channelDescription: 'Reminder alerts',
          importance: Importance.max,
          priority: Priority.high,
        ),
      ),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      uiLocalNotificationDateInterpretation:
      UILocalNotificationDateInterpretation.absoluteTime,
    );
  }

  // 🔁 Timer
  void startTimer() {
    timer = Timer.periodic(Duration(seconds: 1), (timer) {
      checkReminders();
    });
  }

  // ✅ FIXED HERE
  void checkReminders() {
    final now = TimeOfDay.now().format(context);

    for (var reminder in reminders) {
      if (reminder.time == now && !reminder.triggered) {
        reminder.triggered = true; // ✅ prevent repeat
        showAlert(reminder.task);
        saveReminders(); // ✅ save state
      }
    }
  }

  void showAlert(String task) {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: Text("⏰ Reminder"),
          content: Text(task),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text("OK"),
            )
          ],
        );
      },
    );
  }

  void saveReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final data = reminders.map((r) => jsonEncode(r.toJson())).toList();
    prefs.setStringList('reminders', data);
  }

  void loadReminders() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList('reminders');

    if (data != null) {
      setState(() {
        reminders = data
            .map((item) => Reminder.fromJson(jsonDecode(item)))
            .toList();
      });
    }
  }

  void pickTime() async {
    TimeOfDay? time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
    );

    if (time != null) {
      setState(() {
        selectedTime = time;
      });
    }
  }

  void addReminder() {
    if (taskController.text.isEmpty || selectedTime == null) return;

    final reminder = Reminder(
      task: taskController.text,
      time: selectedTime!.format(context),
    );

    setState(() {
      reminders.add(reminder);
    });

    scheduleNotification(taskController.text, selectedTime!);
    saveReminders();

    taskController.clear();
    selectedTime = null;
  }

  void deleteReminder(int index) {
    setState(() {
      reminders.removeAt(index);
    });
    saveReminders();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text("Smart Reminder"),
        centerTitle: true,
      ),
      body: Padding(
        padding: EdgeInsets.all(16),
        child: Column(
          children: [

            TextField(
              controller: taskController,
              decoration: InputDecoration(
                hintText: "Enter your task...",
                prefixIcon: Icon(Icons.edit),
                filled: true,
                fillColor: Colors.grey[200],
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),

            SizedBox(height: 12),

            ElevatedButton.icon(
              onPressed: pickTime,
              icon: Icon(Icons.access_time),
              label: Text("Pick Time"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.lightGreenAccent,
                minimumSize: Size(double.infinity, 50),
              ),
            ),

            if (selectedTime != null)
              Padding(
                padding: EdgeInsets.all(8),
                child: Text(
                  "⏰ ${selectedTime!.format(context)}",
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
              ),

            SizedBox(height: 10),

            ElevatedButton(
              onPressed: addReminder,
              child: Text("Add Reminder"),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.tealAccent,
                minimumSize: Size(double.infinity, 50),
              ),
            ),

            SizedBox(height: 20),

            Expanded(
              child: reminders.isEmpty
                  ? Center(child: Text("No reminders yet"))
                  : ListView.builder(
                itemCount: reminders.length,
                itemBuilder: (context, index) {
                  return Card(
                    elevation: 5,
                    margin: EdgeInsets.symmetric(vertical: 8),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: ListTile(
                      leading: Icon(Icons.notifications_active,
                          color: Colors.amber),
                      title: Text(reminders[index].task),
                      subtitle: Text(reminders[index].time),
                      trailing: IconButton(
                        icon: Icon(Icons.delete, color: Colors.red),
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