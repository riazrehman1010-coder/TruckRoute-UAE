
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const TruckRouteApp());
}

class TruckRouteApp extends StatelessWidget {
  const TruckRouteApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'TruckRoute UAE',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorSchemeSeed: Colors.orange,
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: const TruckHome(),
    );
  }
}

class CameraReport {
  final String type;
  final double lat;
  final double lon;
  final String status;
  final DateTime time;

  CameraReport({
    required this.type,
    required this.lat,
    required this.lon,
    required this.status,
    required this.time,
  });

  Map<String, dynamic> toJson() => {
    'type': type,
    'lat': lat,
    'lon': lon,
    'status': status,
    'time': time.toIso8601String(),
  };

  factory CameraReport.fromJson(Map<String, dynamic> json) {
    return CameraReport(
      type: json['type'] ?? 'Camera report',
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      status: json['status'] ?? 'Unverified',
      time: DateTime.tryParse(json['time'] ?? '') ?? DateTime.now(),
    );
  }
}

class TruckHome extends StatefulWidget {
  const TruckHome({super.key});

  @override
  State<TruckHome> createState() => _TruckHomeState();
}

class _TruckHomeState extends State<TruckHome> {
  final MapController mapController = MapController();
  final TextEditingController searchController = TextEditingController();
  final TextEditingController speedController =
      TextEditingController(text: '120');
  final TextEditingController weightController =
      TextEditingController();
  final TextEditingController heightController =
      TextEditingController();

  final LatLng uaeCenter = const LatLng(24.4539, 54.3773);

  LatLng currentLocation = const LatLng(24.4539, 54.3773);
  LatLng? destination;
  LatLng? routeStart;

  StreamSubscription<Position>? positionSubscription;

  String vehicle = 'Car';
  double currentSpeed = 0;
  double speedLimit = 120;

  bool gpsEnabled = false;
  bool loading = false;
  bool speedAlertEnabled = true;

  List<LatLng> routePoints = [];
  List<CameraReport> reports = [];

  final List<String> vehicles = [
    'Car',
    'SUV / 4x4',
    'Pickup',
    'Light Truck',
    'Heavy Truck',
    '10/12 Wheel Truck',
    'Trailer',
    'Heavy Bus',
    'School Bus',
    'Passenger Coach',
  ];

  @override
  void initState() {
    super.initState();
    loadReports();
    startGps();
  }

  @override
  void dispose() {
    positionSubscription?.cancel();
    searchController.dispose();
    speedController.dispose();
    weightController.dispose();
    heightController.dispose();
    super.dispose();
  }

  Future<void> loadReports() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('truckroute_reports_v4');

    if (saved == null) return;

    try {
      final List data = jsonDecode(saved);
      if (!mounted) return;
      setState(() {
        reports = data
            .map((e) => CameraReport.fromJson(e))
            .toList();
      });
    } catch (_) {}
  }

  Future<void> saveReports() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'truckroute_reports_v4',
      jsonEncode(reports.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> startGps() async {
    bool service = await Geolocator.isLocationServiceEnabled();

    if (!service) {
      showMessage('Please turn on GPS.');
      return;
    }

    LocationPermission permission = await Geolocator.checkPermission();

    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }

    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      showMessage('Location permission is required.');
      return;
    }

    gpsEnabled = true;

    try {
      Position position = await Geolocator.getCurrentPosition();

      updatePosition(position);

      positionSubscription =
          Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 5,
        ),
      ).listen(updatePosition);
    } catch (_) {
      showMessage('Unable to get GPS location.');
    }
  }

  void updatePosition(Position position) {
    if (!mounted) return;

    setState(() {
      currentLocation = LatLng(
        position.latitude,
        position.longitude,
      );
      currentSpeed = position.speed * 3.6;
    });

    if (speedAlertEnabled &&
        currentSpeed > speedLimit &&
        currentSpeed > 5) {
      showMessage('Speed warning! Slow down.');
    }
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> searchPlace() async {
    final query = searchController.text.trim();

    if (query.isEmpty) return;

    setState(() => loading = true);

    try {
      final uri = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        {
          'q': '$query, UAE',
          'format': 'json',
          'limit': '1',
        },
      );

      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'TruckRouteUAE/4.0',
        },
      );

      final data = jsonDecode(response.body);

      if (data.isNotEmpty) {
        final point = LatLng(
          double.parse(data[0]['lat']),
          double.parse(data[0]['lon']),
        );

        setState(() {
          destination = point;
          mapController.move(point, 14);
        });
      } else {
        showMessage('Location not found.');
      }
    } catch (_) {
      showMessage('Search failed. Check internet.');
    }

    if (mounted) setState(() => loading = false);
  }

  Future<void> calculateRoute() async {
    if (destination == null) {
      showMessage('Search or select a destination first.');
      return;
    }

    setState(() => loading = true);

    try {
      final start = currentLocation;
      final end = destination!;

      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${start.longitude},${start.latitude};'
        '${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url);
      final data = jsonDecode(response.body);

      if (data['routes'] == null ||
          (data['routes'] as List).isEmpty) {
        showMessage('No route found.');
      } else {
        final coordinates =
            data['routes'][0]['geometry']['coordinates'] as List;

        setState(() {
          routePoints = coordinates.map((point) {
            return LatLng(
              (point[1] as num).toDouble(),
              (point[0] as num).toDouble(),
            );
          }).toList();
        });

        final bounds = LatLngBounds.fromPoints(routePoints);

        mapController.fitCamera(
          CameraFit.bounds(
            bounds: bounds,
            padding: const EdgeInsets.all(45),
          ),
        );

        showMessage(
          'Route found. This is a general car route, not a verified truck-legal route.',
        );
      }
    } catch (_) {
      showMessage('Route service unavailable.');
    }

    if (mounted) setState(() => loading = false);
  }

  void addCameraReport(String type) {
    final report = CameraReport(
      type: type,
      lat: currentLocation.latitude,
      lon: currentLocation.longitude,
      status: 'Unverified',
      time: DateTime.now(),
    );

    setState(() {
      reports.add(report);
    });

    saveReports();

    showMessage(
      '$type report saved on this phone as unverified.',
    );
  }

  void showReportMenu() {
    showModalBottomSheet(
      context: context,
      builder: (context) {
        final types = [
          'Fixed Camera',
          'Radar',
          'Mobile Camera',
          'Hidden Camera',
          'Accident',
          'Road Hazard',
          'Road Closure',
        ];

        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Report at my current location',
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...types.map((type) {
                return ListTile(
                  leading: const Icon(
                    Icons.report_problem,
                    color: Colors.orange,
                  ),
                  title: Text(type),
                  onTap: () {
                    Navigator.pop(context);
                    addCameraReport(type);
                  },
                );
              }),
            ],
          ),
        );
      },
    );
  }

  Future<void> shareLocation() async {
    await Share.share(
      'My location: '
      'https://www.google.com/maps/search/?api=1&query='
      '${currentLocation.latitude},${currentLocation.longitude}',
    );
  }

  List<Marker> get reportMarkers {
    return reports.map((report) {
      return Marker(
        point: LatLng(report.lat, report.lon),
        width: 45,
        height: 55,
        child: GestureDetector(
          onTap: () {
            showMessage(
              '${report.type} - ${report.status}. '
              'Saved on this phone only.',
            );
          },
          child: const Icon(
            Icons.camera_alt,
            color: Colors.red,
            size: 34,
          ),
        ),
      );
    }).toList();
  }

  void openVehicleSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Vehicle Settings',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 15),
                    DropdownButtonFormField<String>(
                      value: vehicle,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Type',
                        border: OutlineInputBorder(),
                      ),
                      items: vehicles.map((v) {
                        return DropdownMenuItem(
                          value: v,
                          child: Text(v),
                        );
                      }).toList(),
                      onChanged: (value) {
                        if (value != null) {
                          setSheetState(() => vehicle = value);
                          setState(() => vehicle = value);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: weightController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle weight (tonnes)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: heightController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle height (metres)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 15),
                    const Text(
                      'These details are saved as vehicle information. '
                      'Official restriction matching is not active yet.',
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Save'),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void openSpeedSettings() {
    showDialog(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Speed Alert'),
          content: TextField(
            controller: speedController,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Manual speed limit (km/h)',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final value = double.tryParse(speedController.text);

                if (value != null && value > 0) {
                  setState(() {
                    speedLimit = value;
                    speedAlertEnabled = true;
                  });
                }

                Navigator.pop(context);
              },
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'TruckRoute UAE V4',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        actions: [
          IconButton(
            onPressed: openVehicleSettings,
            icon: const Icon(Icons.local_shipping),
            tooltip: 'Vehicle',
          ),
          IconButton(
            onPressed: openSpeedSettings,
            icon: const Icon(Icons.speed),
            tooltip: 'Speed limit',
          ),
          IconButton(
            onPressed: shareLocation,
            icon: const Icon(Icons.share_location),
            tooltip: 'Share location',
          ),
        ],
      ),
      body: Column(
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            color: Colors.orange.shade900,
            child: Text(
              'Vehicle: $vehicle  |  Speed: ${currentSpeed.toStringAsFixed(0)} km/h',
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: searchController,
                    decoration: const InputDecoration(
                      hintText: 'Search UAE location',
                      prefixIcon: Icon(Icons.search),
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => searchPlace(),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton.filled(
                  onPressed: loading ? null : searchPlace,
                  icon: const Icon(Icons.search),
                ),
              ],
            ),
          ),
          Expanded(
            child: FlutterMap(
              mapController: mapController,
              options: MapOptions(
                initialCenter: uaeCenter,
                initialZoom: 7,
                onTap: (tapPosition, point) {
                  setState(() {
                    destination = point;
                  });
                  showMessage('Destination selected.');
                },
              ),
              children: [
                TileLayer(
                  urlTemplate:
                    'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.truckroute.uae',
                ),
                if (routePoints.isNotEmpty)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: routePoints,
                        strokeWidth: 5,
                        color: Colors.blue,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    Marker(
                      point: currentLocation,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.my_location,
                        color: Colors.blue,
                        size: 34,
                      ),
                    ),
                    if (destination != null)
                      Marker(
                        point: destination!,
                        width: 45,
                        height: 45,
                        child: const Icon(
                          Icons.location_on,
                          color: Colors.green,
                          size: 40,
                        ),
                      ),
                    ...reportMarkers,
                  ],
                ),
                RichAttributionWidget(
                  attributions: [
                    TextSourceAttribution('OpenStreetMap contributors'),
                  ],
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(10),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: startGps,
                        icon: const Icon(Icons.gps_fixed),
                        label: const Text('My Location'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: loading ? null : calculateRoute,
                        icon: const Icon(Icons.alt_route),
                        label: const Text('Find Route'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: showReportMenu,
                        icon: const Icon(Icons.add_alert),
                        label: const Text('Report Camera / Hazard'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () {
                          showMessage(
                            'Official UAE road restriction data is not connected yet. '
                            'No road is being marked as legally allowed or prohibited.',
                          );
                        },
                        icon: const Icon(Icons.no_crash),
                        label: const Text('Road Restrictions'),
                      ),
                    ),
                  ],
                ),
                if (loading)
                  const Padding(
                    padding: EdgeInsets.all(8),
                    child: LinearProgressIndicator(),
                  ),
                Text(
                  'Camera reports: ${reports.length} on this phone. '
                  'All reports are unverified and are not shared live.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 11),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
