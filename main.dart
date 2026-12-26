import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:url_launcher/url_launcher.dart';

void main() => runApp(const TruckRouteApp());

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    title: 'TruckRoute UAE',
    theme: ThemeData(colorSchemeSeed: Colors.teal, useMaterial3: true),
    home: const MapHomePage(),
  );
}

class MapHomePage extends StatefulWidget {
  const MapHomePage({super.key});
  @override
  State<MapHomePage> createState() => _MapHomePageState();
}

class _MapHomePageState extends State<MapHomePage> {
  final mapController = MapController();
  String vehicle = 'Car';
  bool speedAlerts = true, voiceNavigation = true, locating = false;
  LatLng current = const LatLng(25.2048, 55.2708);
  LatLng? destination;
  String status = 'Map centered on Dubai. Tap GPS to find your location.';
  final vehicles = const ['Car','SUV / 4x4','Pickup','Light truck','Heavy truck',
    '10/12-wheel truck','Trailer','Heavy bus','School bus','Passenger coach'];

  Future<void> locateMe() async {
    setState(() { locating = true; status = 'Finding your location…'; });
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Please turn on Location/GPS in phone settings.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Location permission was not granted.');
      }
      final p = await Geolocator.getCurrentPosition();
      current = LatLng(p.latitude, p.longitude);
      mapController.move(current, 14);
      setState(() => status = 'Your current GPS location is shown.');
    } catch (e) {
      setState(() => status = e.toString().replaceFirst('Exception: ', ''));
    } finally { setState(() => locating = false); }
  }

  Future<void> openRoute() async {
    if (destination == null) {
      setState(() => status = 'Tap the map to choose a destination first.');
      return;
    }
    final uri = Uri.parse('https://www.google.com/maps/dir/?api=1'
      '&origin=${current.latitude},${current.longitude}'
      '&destination=${destination!.latitude},${destination!.longitude}'
      '&travelmode=driving');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      setState(() => status = 'Could not open Google Maps.');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('TruckRoute UAE'),
      backgroundColor: Colors.teal, foregroundColor: Colors.white,
      actions: [IconButton(onPressed: locating ? null : locateMe,
        icon: const Icon(Icons.my_location))]),
    body: Column(children: [
      Padding(padding: const EdgeInsets.all(10), child: DropdownButtonFormField<String>(
        value: vehicle, isExpanded: true,
        decoration: const InputDecoration(labelText: 'Vehicle type',
          border: OutlineInputBorder()),
        items: vehicles.map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
        onChanged: (v) => setState(() => vehicle = v ?? 'Car'))),
      Expanded(child: FlutterMap(mapController: mapController,
        options: MapOptions(initialCenter: current, initialZoom: 7.5,
          onTap: (tap, point) => setState(() {
            destination = point;
            status = 'Destination selected. Verify road restrictions before travel.';
          })),
        children: [
          TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
            userAgentPackageName: 'com.example.truckroute_uae'),
          MarkerLayer(markers: [
            Marker(point: current, width: 40, height: 40,
              child: const Icon(Icons.my_location, color: Colors.blue, size: 32)),
            if (destination != null) Marker(point: destination!, width: 44, height: 44,
              child: const Icon(Icons.location_pin, color: Colors.red, size: 42)),
          ]),
          RichAttributionWidget(attributions: [
            TextSourceAttribution('© OpenStreetMap contributors')]),
        ])),
      Container(width: double.infinity, padding: const EdgeInsets.all(12),
        color: Theme.of(context).colorScheme.surfaceContainer,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(status, style: const TextStyle(fontSize: 12)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Speed-limit alerts (not connected yet)'),
            value: speedAlerts, onChanged: (v) => setState(() => speedAlerts = v)),
          SwitchListTile(dense: true, contentPadding: EdgeInsets.zero,
            title: const Text('Voice navigation (not connected yet)'),
            value: voiceNavigation, onChanged: (v) => setState(() => voiceNavigation = v)),
          FilledButton.icon(onPressed: openRoute, icon: const Icon(Icons.directions),
            label: const Text('Open route in Google Maps')),
          const Text('Prototype: map, GPS position and destination pin are included. '
            'Google Maps opens a standard car route, not a verified truck/bus-legal route. '
            'Official UAE restrictions, vehicle limits, speed alerts, live traffic and '
            'voice guidance are not connected yet. Verify road signs and rules.',
            style: TextStyle(fontSize: 11, color: Colors.black54)),
        ])),
    ]),
  );
}
