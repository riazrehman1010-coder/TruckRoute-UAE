
import 'package:flutter/material.dart';

void main() => runApp(const TruckRouteApp());

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'TruckRoute UAE',
      theme: ThemeData(
        colorSchemeSeed: Colors.teal,
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  String vehicle = 'Car';
  final from = TextEditingController();
  final to = TextEditingController();
  final weight = TextEditingController();
  final height = TextEditingController();

  bool speedAlerts = true;
  bool voiceNavigation = true;

  @override
  Widget build(BuildContext context) {
    final vehicles = [
      'Car', 'SUV / 4x4', 'Pickup', 'Light truck',
      'Heavy truck', '10/12-wheel truck', 'Trailer',
      'Heavy bus', 'School bus', 'Passenger coach'
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('TruckRoute UAE'),
        backgroundColor: Colors.teal,
        foregroundColor: Colors.white,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'Vehicle-specific journey planner',
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            value: vehicle,
            decoration: const InputDecoration(
              labelText: 'Vehicle type',
              border: OutlineInputBorder(),
            ),
            items: vehicles.map((v) =>
              DropdownMenuItem(value: v, child: Text(v))
            ).toList(),
            onChanged: (v) =>
              setState(() => vehicle = v ?? 'Car'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: weight,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Vehicle weight (tonnes)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: height,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Vehicle height (metres)',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: from,
            decoration: const InputDecoration(
              labelText: 'Starting location',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: to,
            decoration: const InputDecoration(
              labelText: 'Destination',
              border: OutlineInputBorder(),
            ),
          ),
          SwitchListTile(
            title: const Text('Speed-limit alerts'),
            value: speedAlerts,
            onChanged: (v) =>
              setState(() => speedAlerts = v),
          ),
          SwitchListTile(
            title: const Text('Voice navigation'),
            value: voiceNavigation,
            onChanged: (v) =>
              setState(() => voiceNavigation = v),
          ),
          FilledButton.icon(
            onPressed: () {
              showDialog(
                context: context,
                builder: (_) => AlertDialog(
                  title: const Text('Route check'),
                  content: const Text(
                    'Official UAE road restrictions and '
                    'vehicle-legal routing are not connected yet.'
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              );
            },
            icon: const Icon(Icons.route),
            label: const Text('Check vehicle route'),
          ),
        ],
      ),
    );
  }
}
