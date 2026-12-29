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
        scaffoldBackgroundColor: const Color(0xFF101820),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
      ),
      home: const TruckHome(),
    );
  }
}

class RoadReport {
  final String type;
  final double lat;
  final double lon;
  final String status;
  final String time;

  RoadReport({
    required this.type,
    required this.lat,
    required this.lon,
    this.status = 'Unverified',
    required this.time,
  });

  Map<String, dynamic> toJson() => {
    'type': type,
    'lat': lat,
    'lon': lon,
    'status': status,
    'time': time,
  };

  factory RoadReport.fromJson(Map<String, dynamic> json) {
    return RoadReport(
      type: json['type'],
      lat: (json['lat'] as num).toDouble(),
      lon: (json['lon'] as num).toDouble(),
      status: json['status'] ?? 'Unverified',
      time: json['time'] ?? '',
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

  final LatLng uaeCenter = const LatLng(24.4539, 54.3773);

  LatLng? currentLocation;
  LatLng? destination;
  List<LatLng> routePoints = [];
  List<RoadReport> reports = [];

  String selectedVehicle = 'Heavy Truck';
  String mapStyle = 'Normal';
  String routeDistance = '';
  String routeDuration = '';
  double currentSpeed = 0;
  double speedLimit = 120;

  bool loading = false;
  bool alertsEnabled = true;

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
    getLocation();
  }

  @override
  void dispose() {
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadReports() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getStringList('truckroute_reports_v5') ?? [];
    if (!mounted) return;
    setState(() {
      reports = data.map((e) {
        return RoadReport.fromJson(jsonDecode(e));
      }).toList();
    });
  }

  Future<void> saveReports() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'truckroute_reports_v5',
      reports.map((e) => jsonEncode(e.toJson())).toList(),
    );
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(text)),
    );
  }

  Future<void> getLocation() async {
    try {
      bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        message('Please turn on GPS location');
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        message('Location permission is required');
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) return;

      setState(() {
        currentLocation = LatLng(position.latitude, position.longitude);
        currentSpeed = position.speed * 3.6;
      });

      mapController.move(currentLocation!, 15);

      if (alertsEnabled && currentSpeed > speedLimit) {
        message('Speed warning: You are over your set speed limit!');
      }
    } catch (e) {
      message('GPS error. Please try again.');
    }
  }

  Future<void> searchPlace(String query) async {
    if (query.trim().isEmpty) return;

    setState(() => loading = true);

    try {
      final url = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?format=json&limit=1&q=${Uri.encodeComponent(query)}, UAE',
      );

      final response = await http.get(
        url,
        headers: {'User-Agent': 'TruckRouteUAE/5.0'},
      );

      final data = jsonDecode(response.body);

      if (data.isEmpty) {
        message('Location not found');
      } else {
        final place = LatLng(
          double.parse(data[0]['lat']),
          double.parse(data[0]['lon']),
        );

        setState(() {
          destination = place;
          routePoints = [];
        });

        mapController.move(place, 15);
        message('Destination selected');
      }
    } catch (e) {
      message('Search failed. Try again.');
    }

    if (mounted) setState(() => loading = false);
  }

  Future<void> calculateRoute() async {
    if (currentLocation == null || destination == null) {
      message('First select your location and destination');
      return;
    }

    setState(() => loading = true);

    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${currentLocation!.longitude},${currentLocation!.latitude};'
        '${destination!.longitude},${destination!.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url);
      final data = jsonDecode(response.body);

      if (data['routes'] == null || data['routes'].isEmpty) {
        message('Route not found');
      } else {
        final route = data['routes'][0];
        final coordinates = route['geometry']['coordinates'] as List;

        setState(() {
          routePoints = coordinates.map((point) {
            return LatLng(
              (point[1] as num).toDouble(),
              (point[0] as num).toDouble(),
            );
          }).toList();

          routeDistance =
              '${(route['distance'] / 1000).toStringAsFixed(1)} km';
          routeDuration =
              '${(route['duration'] / 60).round()} min';
        });

        if (routePoints.isNotEmpty) {
          mapController.move(routePoints.first, 11);
        }

        message('Route calculated');
      }
    } catch (e) {
      message('Could not calculate route');
    }

    if (mounted) setState(() => loading = false);
  }

  Future<void> openWhatsAppLocation() async {
    final controller = TextEditingController();

    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('WhatsApp Location'),
        content: TextField(
          controller: controller,
          maxLines: 3,
          decoration: const InputDecoration(
            hintText: 'Paste WhatsApp location link or coordinates',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('Open Location'),
          ),
        ],
      ),
    );

    if (value == null || value.trim().isEmpty) return;

    final text = value.trim();
    double? lat;
    double? lon;

    final uri = Uri.tryParse(text);

    if (uri != null) {
      final query = uri.queryParameters['q'] ??
          uri.queryParameters['query'] ??
          uri.queryParameters['ll'];

      if (query != null) {
        final match = RegExp(
          r'(-?\d+(?:\.\d+)?)[,\s]+(-?\d+(?:\.\d+)?)',
        ).firstMatch(query);

        if (match != null) {
          lat = double.tryParse(match.group(1)!);
          lon = double.tryParse(match.group(2)!);
        }
      }

      final atMatch = RegExp(
        r'@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)',
      ).firstMatch(text);

      if (atMatch != null) {
        lat = double.tryParse(atMatch.group(1)!);
        lon = double.tryParse(atMatch.group(2)!);
      }
    }

    final directMatch = RegExp(
      r'(-?\d+(?:\.\d+)?)[,\s]+(-?\d+(?:\.\d+)?)',
    ).firstMatch(text);

    if (lat == null && directMatch != null) {
      lat = double.tryParse(directMatch.group(1)!);
      lon = double.tryParse(directMatch.group(2)!);
    }

    if (lat != null &&
        lon != null &&
        lat >= -90 &&
        lat <= 90 &&
        lon >= -180 &&
        lon <= 180) {
      setState(() {
        destination = LatLng(lat!, lon!);
        routePoints = [];
      });
      mapController.move(destination!, 16);
      message('WhatsApp location selected');
      return;
    }

    if (text.contains('maps.app.goo.gl') ||
        text.contains('goo.gl/maps')) {
      message(
        'Short Google Maps links cannot be read directly. '
        'Open the link and copy its full coordinates or address.',
      );
      return;
    }

    await searchPlace(text);
  }

  Future<void> addReport(String type) async {
    if (currentLocation == null) {
      message('First get your GPS location');
      return;
    }

    final report = RoadReport(
      type: type,
      lat: currentLocation!.latitude,
      lon: currentLocation!.longitude,
      time: DateTime.now().toString(),
    );

    setState(() => reports.add(report));
    await saveReports();

    message('$type report saved on this phone');
  }

  void showReportsMenu() {
    final types = [
      'Fixed Speed Camera',
      'Radar',
      'Mobile Camera',
      'Hidden Camera',
      'Accident',
      'Road Hazard',
      'Road Closure',
    ];

    showModalBottomSheet(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const ListTile(
              title: Text(
                'Report on Road',
                style: TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text('Your report will be saved locally'),
            ),
            ...types.map((type) => ListTile(
              leading: const Icon(Icons.report_problem),
              title: Text(type),
              onTap: () {
                Navigator.pop(context);
                addReport(type);
              },
            )),
          ],
        ),
      ),
    );
  }

  void showVehicleSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Choose Your Vehicle',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 15),
                DropdownButtonFormField<String>(
                  value: selectedVehicle,
                  isExpanded: true,
                  items: vehicles.map((vehicle) {
                    return DropdownMenuItem(
                      value: vehicle,
                      child: Text(vehicle),
                    );
                  }).toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    setSheetState(() {});
                    setState(() => selectedVehicle = value);
                  },
                ),
                const SizedBox(height: 15),
                const Text(
                  'Vehicle selection is saved for display only. '
                  'Verified legal truck routing is not connected yet.',
                ),
                const SizedBox(height: 15),
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Done'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void showSpeedSettings() {
    final controller = TextEditingController(
      text: speedLimit.round().toString(),
    );

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Speed Limit'),
        content: TextField(
          controller: controller,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Speed limit in km/h',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final value = double.tryParse(controller.text);
              if (value != null && value > 0) {
                setState(() => speedLimit = value);
              }
              Navigator.pop(context);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void changeMapStyle() {
    setState(() {
      mapStyle = mapStyle == 'Normal' ? 'Satellite' : 'Normal';
    });
  }

  Widget roundButton(IconData icon, String label, VoidCallback onTap) {
    return Material(
      color: const Color(0xFF202B35),
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: 13,
            vertical: 12,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: Colors.white, size: 23),
              const SizedBox(height: 5),
              Text(label, style: const TextStyle(fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tileUrl = mapStyle == 'Satellite'
        ? 'https://server.arcgisonline.com/ArcGIS/rest/services/World_Imagery/MapServer/tile/{z}/{y}/{x}'
        : 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';

    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: uaeCenter,
              initialZoom: 7,
              onTap: (tapPosition, point) {
                setState(() {
                  destination = point;
                  routePoints = [];
                });
                message('Destination selected');
              },
            ),
            children: [
              TileLayer(
                urlTemplate: tileUrl,
                userAgentPackageName: 'com.truckroute.uae',
              ),
              if (routePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      color: Colors.blue,
                      strokeWidth: 6,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  if (currentLocation != null)
                    Marker(
                      point: currentLocation!,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.my_location,
                        color: Colors.blue,
                        size: 35,
                      ),
                    ),
                  if (destination != null)
                    Marker(
                      point: destination!,
                      width: 45,
                      height: 45,
                      child: const Icon(
                        Icons.location_pin,
                        color: Colors.red,
                        size: 42,
                      ),
                    ),
                  ...reports.map((report) => Marker(
                    point: LatLng(report.lat, report.lon),
                    width: 42,
                    height: 42,
                    child: const Icon(
                      Icons.warning_amber_rounded,
                      color: Colors.deepOrange,
                      size: 32,
                    ),
                  )),
                ],
              ),
              const RichAttributionWidget(
                attributions: [
                  TextSourceAttribution('OpenStreetMap contributors'),
                  TextSourceAttribution('Esri World Imagery'),
                ],
              ),
            ],
          ),

          // Top search bar
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Material(
                elevation: 8,
                color: const Color(0xFF202B35),
                borderRadius: BorderRadius.circular(18),
                child: Row(
                  children: [
                    const Padding(
                      padding: EdgeInsets.all(13),
                      child: Icon(Icons.menu, color: Colors.white),
                    ),
                    Expanded(
                      child: TextField(
                        controller: searchController,
                        textInputAction: TextInputAction.search,
                        onSubmitted: searchPlace,
                        decoration: const InputDecoration(
                          hintText: 'Search places or destination',
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.search),
                      onPressed: () => searchPlace(searchController.text),
                    ),
                    IconButton(
                      icon: const Icon(Icons.share_location),
                      tooltip: 'WhatsApp Location',
                      onPressed: openWhatsAppLocation,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Right map controls
          Positioned(
            right: 12,
            top: 115,
            child: Column(
              children: [
                FloatingActionButton.small(
                  heroTag: 'gps',
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  onPressed: getLocation,
                  child: const Icon(Icons.my_location),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'layers',
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  onPressed: changeMapStyle,
                  child: const Icon(Icons.layers),
                ),
                const SizedBox(height: 10),
                FloatingActionButton.small(
                  heroTag: 'speed',
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  onPressed: showSpeedSettings,
                  child: const Icon(Icons.speed),
                ),
              ],
            ),
          ),

          // Bottom Google Maps style panel
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(15, 14, 15, 12),
                decoration: const BoxDecoration(
                  color: Color(0xFF101820),
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black45,
                      blurRadius: 15,
                    ),
                  ],
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white38,
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        const Icon(
                          Icons.local_shipping,
                          color: Colors.tealAccent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            selectedVehicle,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        Text(
                          '${currentSpeed.round()} km/h',
                          style: const TextStyle(
                            color: Colors.tealAccent,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        IconButton(
                          onPressed: () {
                            setState(() {
                              alertsEnabled = !alertsEnabled;
                            });
                          },
                          icon: Icon(
                            alertsEnabled
                                ? Icons.notifications_active
                                : Icons.notifications_off,
                          ),
                        ),
                      ],
                    ),
                    if (routeDistance.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Text('Distance: $routeDistance'),
                            const SizedBox(width: 18),
                            Text('Time: $routeDuration'),
                          ],
                        ),
                      ),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: showVehicleSettings,
                            icon: const Icon(Icons.directions_car),
                            label: const Text('Vehicle'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: loading ? null : calculateRoute,
                            icon: const Icon(Icons.navigation),
                            label: const Text('Go'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        roundButton(
                          Icons.report,
                          'Report',
                          showReportsMenu,
                        ),
                        roundButton(
                          Icons.location_on,
                          'WhatsApp',
                          openWhatsAppLocation,
                        ),
                        roundButton(
                          Icons.speed,
                          'Speed',
                          showSpeedSettings,
                        ),
                        roundButton(
                          Icons.share,
                          'Share',
                          () {
                            if (currentLocation == null) {
                              message('Get GPS location first');
                              return;
                            }
                            Share.share(
                              'My location: '
                              'https://www.google.com/maps?q='
                              '${currentLocation!.latitude},'
                              '${currentLocation!.longitude}',
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'TruckRoute UAE • Road restrictions and camera '
                      'data are not yet verified or live.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                    if (loading)
                      const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
