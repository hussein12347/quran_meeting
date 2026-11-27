import 'package:flutter/material.dart';
import 'package:quran_meeting/features/schedule/presentation/views/schedule_view.dart';
import 'package:quran_meeting/features/settings/presentation/views/settings_view.dart';
import 'package:quran_meeting/generated/l10n.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int currentIndex = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Quran Meeting"),
        actions: [
          IconButton(
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SettingsView()),
              );
            },
            icon: const Icon(Icons.settings),
          ),
        ],
      ),

      body: ScheduleView(),

      bottomNavigationBar: BottomNavigationBar(
        currentIndex: currentIndex,
        onTap: (index) {
          setState(() {
            currentIndex = index;
          });
        },

        items: [
          BottomNavigationBarItem(
            icon: Icon(Icons.home),
            label: S.of(context).home,
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.book),
            label: S.of(context).quran,
          ),
        ],
      ),
    );
  }
}
