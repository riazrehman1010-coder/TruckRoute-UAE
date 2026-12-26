
import 'package:flutter/material.dart';

void main() {
  runApp(const TruckRouteApp());
}

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TruckRoute UAE',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101827),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.orange,
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final fromController = TextEditingController();
  final toController = TextEditingController();
  final sharedController = TextEditingController();

  String vehicle = 'Heavy Truck';
  String speed = '80 km/h';
  int page = 0;

  final vehicles = [
    {'name': 'Car', 'icon': Icons.directions_car},
    {'name': 'Bus', 'icon': Icons.directions_bus},
    {'name': 'Heavy Truck', 'icon': Icons.local_shipping},
  ];

  @override
  void dispose() {
    fromController.dispose();
    toController.dispose();
    sharedController.dispose();
    super.dispose();
  }

  Widget vehicleCard(String name, IconData icon) {
    final selected = vehicle == name;

    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => vehicle = name),
        child: Container(
          margin: const EdgeInsets.all(5),
          padding: const EdgeInsets.symmetric(vertical: 15),
          decoration: BoxDecoration(
            color: selected
                ? Colors.orange.withOpacity(0.18)
                : const Color(0xFF202D40),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? Colors.orange : Colors.white12,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, size: 32,
                  color: selected ? Colors.orange : Colors.white70),
              const SizedBox(height: 8),
              Text(name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }

  Widget sectionTitle(String title, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      child: Row(
        children: [
          Icon(icon, color: Colors.orange),
          const SizedBox(width: 9),
          Text(title,
              style: const TextStyle(
                  fontSize: 17, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }

  Widget locationField(
      TextEditingController controller, String hint, IconData icon) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        decoration: InputDecoration(
          prefixIcon: Icon(icon, color: Colors.orange),
          hintText: hint,
          filled: true,
          fillColor: const Color(0xFF202D40),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(13),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }

  Widget homePage() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 12),
          const Text('TRUCKROUTE UAE',
              style: TextStyle(
                  fontSize: 25,
                  fontWeight: FontWeight.w900,
                  color: Colors.orange)),
          const SizedBox(height: 5),
          const Text('Smart Navigation for Every Vehicle',
              style: TextStyle(color: Colors.white60)),
          sectionTitle('Select Your Vehicle', Icons.directions),
          Row(
            children: vehicles.map((v) => vehicleCard(
              v['name'] as String,
              v['icon'] as IconData,
            )).toList(),
          ),
          sectionTitle('Plan Your Journey', Icons.map),
          locationField(fromController, 'Starting Location',
              Icons.my_location),
          locationField(toController, 'Destination',
              Icons.location_on),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.orange,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(13)),
              ),
              onPressed: () {
                if (fromController.text.trim().isEmpty ||
                    toController.text.trim().isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Enter starting point and destination')),
                  );
                  return;
                }
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Route planner interface ready. Live routing is not connected yet.',
                    ),
                  ),
                );
              },
              icon: const Icon(Icons.route),
              label: const Text('PLAN MY ROUTE',
                  style: TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
          sectionTitle('Vehicle Speed Limit', Icons.speed),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 15),
            decoration: BoxDecoration(
              color: const Color(0xFF202D40),
              borderRadius: BorderRadius.circular(12),
            ),
            child: DropdownButton<String>(
              value: speed,
              isExpanded: true,
              underline: const SizedBox(),
              items: ['40 km/h', '60 km/h', '80 km/h',
                '100 km/h', '120 km/h', '140 km/h']
                  .map((s) => DropdownMenuItem(
                    value: s, child: Text(s)))
                  .toList(),
              onChanged: (v) => setState(() => speed = v!),
            ),
          ),
          sectionTitle('UAE Road Restrictions', Icons.warning_amber),
          featureTile(Icons.block, 'Truck Restricted Roads',
              'Check vehicle access restrictions'),
          featureTile(Icons.signpost, 'Road & Bridge Limits',
              'Check height and weight limits'),
          featureTile(Icons.access_time, 'Restricted Timings',
              'Check time-based road restrictions'),
          sectionTitle('Shared Location', Icons.share_location),
          locationField(sharedController, 'Paste shared location or link',
              Icons.link),
          OutlinedButton.icon(
            onPressed: () {
              if (sharedController.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Paste a location first')),
                );
              } else {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text(
                    'Location received. Map connection is not active yet.')),
                );
              }
            },
            icon: const Icon(Icons.location_searching),
            label: const Text('OPEN SHARED LOCATION'),
          ),
          const SizedBox(height: 25),
          const Center(
            child: Text('Made to make UAE roads safer',
                style: TextStyle(color: Colors.white38)),
          ),
        ],
      ),
    );
  }

  Widget featureTile(IconData icon, String title, String subtitle) {
    return Container(
      margin: const EdgeInsets.only(bottom: 9),
      decoration: BoxDecoration(
        color: const Color(0xFF202D40),
        borderRadius: BorderRadius.circular(13),
      ),
      child: ListTile(
        leading: Icon(icon, color: Colors.orange, size: 28),
        title: Text(title, style: const TextStyle(
            fontWeight: FontWeight.bold)),
        subtitle: Text(subtitle,
            style: const TextStyle(color: Colors.white54)),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }

  Widget otherPage(String title, IconData icon, String description) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(25),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: Colors.orange, size: 65),
            const SizedBox(height: 18),
            Text(title, style: const TextStyle(
                fontSize: 23, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            Text(description,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white60)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      homePage(),
      otherPage('Navigation', Icons.navigation,
          'Route navigation and live maps will be connected next.'),
      otherPage('Restrictions', Icons.warning,
          'UAE road restriction information will be connected next.'),
      otherPage('Settings', Icons.settings,
          'Vehicle preferences and app settings.'),
    ];

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF101827),
        title: const Text('TruckRoute UAE',
            style: TextStyle(fontWeight: FontWeight.bold)),
        actions: const [
          Padding(
            padding: EdgeInsets.only(right: 15),
            child: Icon(Icons.local_shipping, color: Colors.orange),
          ),
        ],
      ),
      body: pages[page],
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF202D40),
        indicatorColor: Colors.orange.withOpacity(0.2),
        selectedIndex: page,
        onDestinationSelected: (i) => setState(() => page = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.navigation), label: 'Navigate'),
          NavigationDestination(
              icon: Icon(Icons.warning_amber), label: 'Road Rules'),
          NavigationDestination(
              icon: Icon(Icons.settings), label: 'Settings'),
        ],
      ),
    );
  }
}
