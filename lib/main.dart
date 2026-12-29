
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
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
      debugShowCheckedModeBanner: false,
      title: 'TruckRoute UAE',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF101820),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF00C896),
          brightness: Brightness.dark,
        ),
        useMaterial3: true,
      ),
      home: const HomePage(),
    );
  }
}

class RoadReport {
  final LatLng position;
  final String type;
  final DateTime time;

  RoadReport(this.position, this.type) : time = DateTime.now();
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final MapController mapController = MapController();
  final TextEditingController searchController = TextEditingController();

  LatLng currentLocation = const LatLng(24.4539, 54.3773);
  LatLng? destination;
  LatLng? selectedPoint;

  List<LatLng> routePoints = [];
  List<Marker> markers = [];
  List<RoadReport> reports = [];

  StreamSubscription<Position>? locationSubscription;

  String vehicle = 'Heavy Truck';
  String vehicleWeight = '18 Ton';
  String vehicleHeight = '4.2 m';

  double speedLimit = 100;
  double currentSpeed = 0;

  bool locationReady = false;
  bool followingLocation = true;
  bool voiceAlerts = true;
  bool cameraAlerts = true;
  bool loading = false;

  int selectedTab = 0;

  final Color green = const Color(0xFF00C896);
  final Color panel = const Color(0xFF192630);

  @override
  void initState() {
    super.initState();
    loadSettings();
    startLocation();
  }

  @override
  void dispose() {
    locationSubscription?.cancel();
    searchController.dispose();
    super.dispose();
  }

  Future<void> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();

    if (!mounted) return;

    setState(() {
      vehicle = prefs.getString('vehicle') ?? 'Heavy Truck';
      vehicleWeight = prefs.getString('weight') ?? '18 Ton';
      vehicleHeight = prefs.getString('height') ?? '4.2 m';
      speedLimit = prefs.getDouble('speedLimit') ?? 100;
      voiceAlerts = prefs.getBool('voiceAlerts') ?? true;
      cameraAlerts = prefs.getBool('cameraAlerts') ?? true;
    });
  }

  Future<void> saveSettings() async {
    final prefs = await SharedPreferences.getInstance();

    await prefs.setString('vehicle', vehicle);
    await prefs.setString('weight', vehicleWeight);
    await prefs.setString('height', vehicleHeight);
    await prefs.setDouble('speedLimit', speedLimit);
    await prefs.setBool('voiceAlerts', voiceAlerts);
    await prefs.setBool('cameraAlerts', cameraAlerts);
  }

  Future<void> startLocation() async {
    try {
      bool serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) return;

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.best,
        ),
      );

      updateLocation(position);

      locationSubscription =
          Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 5,
        ),
      ).listen(updateLocation);
    } catch (e) {
      debugPrint('GPS error: $e');
    }
  }

  void updateLocation(Position position) {
    if (!mounted) return;

    setState(() {
      currentLocation =
          LatLng(position.latitude, position.longitude);

      currentSpeed = position.speed * 3.6;
      locationReady = true;
    });

    if (followingLocation) {
      mapController.move(currentLocation, 16);
    }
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
          'User-Agent': 'TruckRouteUAE/3.0',
        },
      );

      if (response.statusCode == 200) {
        final results = jsonDecode(response.body);

        if (results.isNotEmpty) {
          final result = results[0];

          final point = LatLng(
            double.parse(result['lat']),
            double.parse(result['lon']),
          );

          setState(() {
            selectedPoint = point;
            destination = point;
            routePoints.clear();
          });

          mapController.move(point, 15);
          await calculateRoute(point);
        } else {
          showMessage('Location not found');
        }
      }
    } catch (e) {
      showMessage('Search failed. Check internet connection.');
    }

    if (mounted) setState(() => loading = false);
  }

  LatLng? extractCoordinates(String text) {
    final patterns = [
      RegExp(r'(-?\d{1,2}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)'),
      RegExp(r'@(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)'),
      RegExp(r'q=(-?\d{1,2}\.\d+)%2C(-?\d{1,3}\.\d+)'),
      RegExp(r'q=(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)'),
    ];

    for (final pattern in patterns) {
      final match = pattern.firstMatch(text);

      if (match != null) {
        final lat = double.tryParse(match.group(1)!);
        final lng = double.tryParse(match.group(2)!);

        if (lat != null &&
            lng != null &&
            lat >= -90 &&
            lat <= 90 &&
            lng >= -180 &&
            lng <= 180) {
          return LatLng(lat, lng);
        }
      }
    }

    return null;
  }

  Future<void> openSharedLocation() async {
    final controller = TextEditingController();

    await showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: panel,
        title: const Text('Open Shared Location'),
        content: TextField(
          controller: controller,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Paste WhatsApp or Google Maps location link',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              final point = extractCoordinates(controller.text);

              if (point != null) {
                setState(() {
                  destination = point;
                  selectedPoint = point;
                  routePoints.clear();
                });

                mapController.move(point, 16);
                Navigator.pop(context);
                calculateRoute(point);
              } else {
                Navigator.pop(context);
                showMessage(
                  'Coordinates not found. Please use a location link containing coordinates.',
                );
              }
            },
            child: const Text('Open'),
          ),
        ],
      ),
    );

    controller.dispose();
  }

  Future<void> calculateRoute(LatLng target) async {
    setState(() => loading = true);

    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${currentLocation.longitude},${currentLocation.latitude};'
        '${target.longitude},${target.latitude}'
        '?overview=full&geometries=geojson',
      );

      final response = await http.get(url);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);

        if (data['code'] == 'Ok' &&
            data['routes'].isNotEmpty) {
          final coordinates =
              data['routes'][0]['geometry']['coordinates'];

          final points = coordinates.map<LatLng>((p) {
            return LatLng(
              (p[1] as num).toDouble(),
              (p[0] as num).toDouble(),
            );
          }).toList();

          if (mounted) {
            setState(() {
              routePoints = points;
              destination = target;
            });

            if (points.isNotEmpty) {
              final bounds = LatLngBounds.fromPoints(points);
              mapController.fitCamera(
                CameraFit.bounds(
                  bounds: bounds,
                  padding: const EdgeInsets.all(65),
                ),
              );
            }
          }
        } else {
          showMessage('No route found');
        }
      } else {
        showMessage('Route service unavailable');
      }
    } catch (e) {
      showMessage('Unable to calculate route');
    }

    if (mounted) setState(() => loading = false);
  }

  Future<void> reportRoad(String type) async {
    setState(() {
      reports.add(RoadReport(currentLocation, type));
    });

    showMessage('$type report saved on this device');
  }

  Future<void> shareMyLocation() async {
    final text =
        'My location:\n'
        'https://www.google.com/maps?q='
        '${currentLocation.latitude},${currentLocation.longitude}';

    await Share.share(text);
  }

  Future<void> openNavigation() async {
    if (destination == null) {
      showMessage('Please select a destination first');
      return;
    }

    final uri = Uri.parse(
      'https://www.google.com/maps/dir/?api=1'
      '&destination=${destination!.latitude},${destination!.longitude}'
      '&travelmode=driving',
    );

    await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
  }

  void showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: panel,
      ),
    );
  }

  void showVehicleSettings() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: panel,
      builder: (context) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(22),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Vehicle Settings',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 18),
                    DropdownButtonFormField<String>(
                      value: vehicle,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Type',
                      ),
                      items: [
                        'Car',
                        'Bus',
                        'Heavy Bus',
                        'Truck',
                        'Heavy Truck',
                        'Trailer',
                      ].map((v) {
                        return DropdownMenuItem(
                          value: v,
                          child: Text(v),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => vehicle = v);
                        }
                      },
                    ),
                    const SizedBox(height: 15),
                    DropdownButtonFormField<String>(
                      value: vehicleWeight,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Weight',
                      ),
                      items: [
                        '3 Ton',
                        '5 Ton',
                        '10 Ton',
                        '18 Ton',
                        '25 Ton',
                        '40 Ton',
                        '50 Ton',
                      ].map((v) {
                        return DropdownMenuItem(
                          value: v,
                          child: Text(v),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => vehicleWeight = v);
                        }
                      },
                    ),
                    const SizedBox(height: 15),
                    DropdownButtonFormField<String>(
                      value: vehicleHeight,
                      decoration: const InputDecoration(
                        labelText: 'Vehicle Height',
                      ),
                      items: [
                        '2.5 m',
                        '3.0 m',
                        '3.5 m',
                        '4.0 m',
                        '4.2 m',
                        '4.5 m',
                        '5.0 m',
                      ].map((v) {
                        return DropdownMenuItem(
                          value: v,
                          child: Text(v),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => vehicleHeight = v);
                        }
                      },
                    ),
                    const SizedBox(height: 20),
                    Text('Speed Alert: ${speedLimit.round()} km/h'),
                    Slider(
                      value: speedLimit,
                      min: 40,
                      max: 160,
                      divisions: 24,
                      onChanged: (v) {
                        setModalState(() => speedLimit = v);
                      },
                    ),
                    SwitchListTile(
                      title: const Text('Voice Alerts'),
                      value: voiceAlerts,
                      onChanged: (v) {
                        setModalState(() => voiceAlerts = v);
                      },
                    ),
                    SwitchListTile(
                      title: const Text('Camera Alerts'),
                      value: cameraAlerts,
                      onChanged: (v) {
                        setModalState(() => cameraAlerts = v);
                      },
                    ),
                    const SizedBox(height: 15),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          await saveSettings();
                          if (mounted) setState(() {});
                          if (context.mounted) {
                            Navigator.pop(context);
                          }
                        },
                        child: const Text('Save Settings'),
                      ),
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

  Widget actionButton(
    IconData icon,
    String title,
    VoidCallback action,
  ) {
    return InkWell(
      onTap: action,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 13,
        ),
        decoration: BoxDecoration(
          color: panel,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: green, size: 25),
            const SizedBox(height: 7),
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }

  Widget mapWidget() {
    return FlutterMap(
      mapController: mapController,
      options: MapOptions(
        initialCenter: currentLocation,
        initialZoom: 13,
        minZoom: 3,
        maxZoom: 19,
        onTap: (tapPosition, point) {
          setState(() {
            selectedPoint = point;
            destination = point;
          });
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
                strokeWidth: 6,
                color: green,
              ),
            ],
          ),
        MarkerLayer(
          markers: [
            Marker(
              point: currentLocation,
              width: 45,
              height: 45,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.blue,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: Colors.white,
                    width: 3,
                  ),
                ),
                child: const Icon(
                  Icons.navigation,
                  color: Colors.white,
                ),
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
            ...reports.map((report) {
              return Marker(
                point: report.position,
                width: 40,
                height: 40,
                child: Icon(
                  report.type == 'Accident'
                      ? Icons.car_crash
                      : report.type == 'Police'
                          ? Icons.local_police
                          : report.type == 'Radar'
                              ? Icons.camera_alt
                              : Icons.warning,
                  color: Colors.orange,
                  size: 30,
                ),
              );
            }),
          ],
        ),
        RichAttributionWidget(
          attributions: [
            TextSourceAttribution(
              '© OpenStreetMap contributors',
              onTap: () => launchUrl(
                Uri.parse('https://www.openstreetmap.org/copyright'),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget topSearch() {
    return Container(
      margin: const EdgeInsets.all(12),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF17232D),
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            blurRadius: 10,
          ),
        ],
      ),
      child: Row(
        children: [
          Icon(Icons.search, color: green, size: 28),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: searchController,
              onSubmitted: (_) => searchPlace(),
              decoration: const InputDecoration(
                hintText: 'Search UAE destination...',
                border: InputBorder.none,
              ),
            ),
          ),
          IconButton(
            onPressed: searchPlace,
            icon: const Icon(Icons.arrow_forward, color: Colors.white),
          ),
          IconButton(
            onPressed: openSharedLocation,
            icon: const Icon(Icons.share_location, color: Colors.white),
            tooltip: 'Paste shared location',
          ),
        ],
      ),
    );
  }

  Widget speedPanel() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Column(
            children: [
              Text(
                currentSpeed.round().toString(),
                style: TextStyle(
                  fontSize: 35,
                  fontWeight: FontWeight.bold,
                  color: currentSpeed > speedLimit
                      ? Colors.red
                      : green,
                ),
              ),
              const Text('KM/H', style: TextStyle(fontSize: 11)),
            ],
          ),
          const SizedBox(width: 18),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'LIVE SPEED',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'GPS speed reading',
                  style: TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: green, width: 3),
            ),
            child: Text(
              speedLimit.round().toString(),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
    );
  }

  Widget reportPanel() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: panel,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'REPORT ON ROAD',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              reportButton(Icons.car_crash, 'Accident'),
              reportButton(Icons.local_police, 'Police'),
              reportButton(Icons.camera_alt, 'Radar'),
              reportButton(Icons.warning, 'Hazard'),
            ],
          ),
        ],
      ),
    );
  }

  Widget reportButton(IconData icon, String type) {
    return InkWell(
      onTap: () => reportRoad(type),
      child: Column(
        children: [
          CircleAvatar(
            backgroundColor: const Color(0xFF263944),
            child: Icon(icon, color: green),
          ),
          const SizedBox(height: 5),
          Text(type, style: const TextStyle(fontSize: 11)),
        ],
      ),
    );
  }

  Widget bottomNavigation() {
    return NavigationBar(
      selectedIndex: selectedTab,
      backgroundColor: const Color(0xFF17232D),
      indicatorColor: green.withOpacity(0.2),
      onDestinationSelected: (index) {
        setState(() => selectedTab = index);

        if (index == 1) {
          showVehicleSettings();
        } else if (index == 2) {
          openSharedLocation();
        } else if (index == 3) {
          shareMyLocation();
        } else if (index == 0) {
          mapController.move(currentLocation, 16);
          setState(() => followingLocation = true);
        }
      },
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.map_outlined),
          selectedIcon: Icon(Icons.map),
          label: 'Map',
        ),
        NavigationDestination(
          icon: Icon(Icons.local_shipping_outlined),
          label: 'Vehicle',
        ),
        NavigationDestination(
          icon: Icon(Icons.location_searching),
          label: 'Location',
        ),
        NavigationDestination(
          icon: Icon(Icons.share),
          label: 'Share',
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(child: mapWidget()),
            Column(
              children: [
                topSearch(),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: panel,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            children: [
                              Icon(Icons.local_shipping, color: green),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  '$vehicle • $vehicleWeight',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              IconButton(
                                onPressed: showVehicleSettings,
                                icon: const Icon(Icons.tune),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (loading)
                  const LinearProgressIndicator(
                    color: Color(0xFF00C896),
                  ),
                const Spacer(),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 14, bottom: 12),
                    child: Column(
                      children: [
                        FloatingActionButton.small(
                          heroTag: 'gps',
                          backgroundColor: panel,
                          onPressed: () {
                            setState(() => followingLocation = true);
                            mapController.move(currentLocation, 16);
                            startLocation();
                          },
                          child: Icon(Icons.my_location, color: green),
                        ),
                        const SizedBox(height: 9),
                        FloatingActionButton.small(
                          heroTag: 'zoom',
                          backgroundColor: panel,
                          onPressed: () {
                            mapController.move(
                              mapController.camera.center,
                              mapController.camera.zoom + 1,
                            );
                          },
                          child: const Icon(Icons.add),
                        ),
                        const SizedBox(height: 9),
                        FloatingActionButton.small(
                          heroTag: 'minus',
                          backgroundColor: panel,
                          onPressed: () {
                            mapController.move(
                              mapController.camera.center,
                              mapController.camera.zoom - 1,
                            );
                          },
                          child: const Icon(Icons.remove),
                        ),
                      ],
                    ),
                  ),
                ),
                Container(
                  margin: const EdgeInsets.all(12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF101820).withOpacity(0.97),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Column(
                    children: [
                      speedPanel(),
                      const SizedBox(height: 12),
                      reportPanel(),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: openNavigation,
                          icon: const Icon(Icons.navigation),
                          label: const Text('START NAVIGATION'),
                          style: FilledButton.styleFrom(
                            backgroundColor: green,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.all(16),
                          ),
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        locationReady
                            ? 'GPS CONNECTED • $vehicleHeight'
                            : 'WAITING FOR GPS • $vehicleHeight',
                        style: const TextStyle(
                          fontSize: 10,
                          color: Colors.white60,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      bottomNavigationBar: bottomNavigation(),
    );
  }
}
