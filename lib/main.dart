
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';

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
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF101820),
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.green,
          brightness: Brightness.dark,
        ),
      ),
      home: const NavigationScreen(),
    );
  }
}

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() => _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen> {
  final MapController mapController = MapController();
  final TextEditingController searchController = TextEditingController();
  final FlutterTts tts = FlutterTts();

  LatLng currentLocation = const LatLng(25.2048, 55.2708);
  LatLng? destination;

  List<LatLng> routePoints = [];
  List<Map<String, dynamic>> searchResults = [];

  Timer? locationTimer;

  bool locationReady = false;
  bool searching = false;
  bool loadingRoute = false;
  bool navigating = false;
  bool showSettings = false;

  double zoom = 13;
  double vehicleHeight = 4;
  double vehicleWeight = 20;

  String status = 'Connecting GPS...';
  String instruction = 'Select your destination';
  String distanceText = '';
  String durationText = '';

  @override
  void initState() {
    super.initState();
    setupVoice();
    getCurrentLocation();
  }

  Future<void> setupVoice() async {
    await tts.setLanguage('en-US');
    await tts.setSpeechRate(0.48);
  }

  Future<void> getCurrentLocation() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        setState(() => status = 'Please enable GPS');
        return;
      }

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => status = 'Location permission required');
        return;
      }

      Position position =
          await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      if (!mounted) return;

      setState(() {
        currentLocation = LatLng(
          position.latitude,
          position.longitude,
        );
        locationReady = true;
        status = 'GPS connected';
      });

      mapController.move(currentLocation, 16);
      startLiveLocation();
    } catch (e) {
      if (mounted) setState(() => status = 'GPS error');
    }
  }

  void startLiveLocation() {
    locationTimer?.cancel();

    locationTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) async {
        try {
          final position =
              await Geolocator.getCurrentPosition(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
            ),
          );

          if (!mounted) return;

          setState(() {
            currentLocation = LatLng(
              position.latitude,
              position.longitude,
            );
          });
        } catch (_) {}
      },
    );
  }

  Future<void> searchPlaces(String query) async {
    if (query.trim().length < 2) return;

    setState(() {
      searching = true;
      searchResults = [];
    });

    try {
      final uri = Uri.https(
        'nominatim.openstreetmap.org',
        '/search',
        {
          'q': '$query, UAE',
          'format': 'jsonv2',
          'limit': '6',
        },
      );

      final response = await http.get(
        uri,
        headers: {'User-Agent': 'TruckRouteUAE/1.0'},
      );

      if (response.statusCode == 200) {
        final List data = jsonDecode(response.body);

        if (!mounted) return;

        setState(() {
          searchResults = data
              .map<Map<String, dynamic>>(
                (item) => {
                  'name': item['display_name'],
                  'lat': item['lat'],
                  'lon': item['lon'],
                },
              )
              .toList();
        });
      }
    } catch (_) {
      if (mounted) status = 'Search connection error';
    }

    if (mounted) {
      setState(() => searching = false);
    }
  }

  void selectDestination(Map<String, dynamic> item) {
    final point = LatLng(
      double.parse(item['lat'].toString()),
      double.parse(item['lon'].toString()),
    );

    setState(() {
      destination = point;
      searchController.text = item['name'];
      searchResults = [];
      routePoints = [];
      instruction = 'Destination selected';
    });

    mapController.move(point, 14);
    FocusScope.of(context).unfocus();
  }

  Future<void> calculateRoute() async {
    if (destination == null) {
      setState(() => status = 'Select a destination first');
      return;
    }

    setState(() {
      loadingRoute = true;
      status = 'Calculating route...';
    });

    try {
      final uri = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${currentLocation.longitude},${currentLocation.latitude};'
        '${destination!.longitude},${destination!.latitude}'
        '?overview=full&geometries=geojson&steps=true',
      );

      final response = await http.get(uri);

      if (response.statusCode != 200) {
        throw Exception('Route service unavailable');
      }

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List;

      if (routes.isEmpty) throw Exception('No route found');

      final route = routes.first;
      final coordinates =
          route['geometry']['coordinates'] as List;

      final points = coordinates.map<LatLng>((coordinate) {
        return LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        );
      }).toList();

      final meters = (route['distance'] as num).toDouble();
      final seconds = (route['duration'] as num).toDouble();

      if (!mounted) return;

      setState(() {
        routePoints = points;
        distanceText =
            '${(meters / 1000).toStringAsFixed(1)} km';
        durationText = '${(seconds / 60).round()} min';
        instruction = 'Route ready';
        status = 'Route calculated';
        loadingRoute = false;
      });

      fitRoute();
    } catch (e) {
      if (mounted) {
        setState(() {
          loadingRoute = false;
          status = 'Route error: $e';
        });
      }
    }
  }

  void fitRoute() {
    if (routePoints.isEmpty) return;

    mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(routePoints),
        padding: const EdgeInsets.all(65),
      ),
    );
  }

  Future<void> startNavigation() async {
    if (routePoints.isEmpty) {
      await calculateRoute();
    }

    if (!mounted || routePoints.isEmpty) return;

    setState(() {
      navigating = true;
      instruction = 'Navigation started';
      status = 'Navigation active';
    });

    await tts.speak('Navigation started. Follow the route.');
  }

  Future<void> stopNavigation() async {
    setState(() {
      navigating = false;
      instruction = 'Navigation stopped';
      status = 'Navigation stopped';
    });

    await tts.stop();
  }

  void zoomIn() {
    zoom = (zoom + 1).clamp(3, 19).toDouble();
    mapController.move(mapController.camera.center, zoom);
  }

  void zoomOut() {
    zoom = (zoom - 1).clamp(3, 19).toDouble();
    mapController.move(mapController.camera.center, zoom);
  }

  Widget mapButton(IconData icon, VoidCallback action) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: FloatingActionButton.small(
        heroTag: null,
        backgroundColor: const Color(0xFF18232E),
        onPressed: action,
        child: Icon(icon),
      ),
    );
  }

  @override
  void dispose() {
    locationTimer?.cancel();
    searchController.dispose();
    tts.stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: currentLocation,
              initialZoom: 13,
              minZoom: 3,
              maxZoom: 19,
              onTap: (tapPosition, point) {
                setState(() {
                  destination = point;
                  routePoints = [];
                  instruction = 'Map destination selected';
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
                      strokeWidth: 8,
                      color: Colors.blue.withOpacity(0.25),
                    ),
                    Polyline(
                      points: routePoints,
                      strokeWidth: 5,
                      color: Colors.blueAccent,
                    ),
                  ],
                ),
              MarkerLayer(
                markers: [
                  Marker(
                    point: currentLocation,
                    width: 48,
                    height: 48,
                    child: const Icon(
                      Icons.navigation,
                      color: Colors.blue,
                      size: 38,
                    ),
                  ),
                  if (destination != null)
                    Marker(
                      point: destination!,
                      width: 50,
                      height: 50,
                      child: const Icon(
                        Icons.location_on,
                        color: Colors.red,
                        size: 45,
                      ),
                    ),
                ],
              ),
              RichAttributionWidget(
                attributions: [
                  TextSourceAttribution(
                    'OpenStreetMap contributors',
                  ),
                ],
              ),
            ],
          ),

          SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Material(
                    color: const Color(0xFF17232D),
                    borderRadius: BorderRadius.circular(16),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(
                                Icons.local_shipping,
                                color: Colors.greenAccent,
                                size: 30,
                              ),
                            ),
                            const Expanded(
                              child: Text(
                                'TRUCKROUTE UAE',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 18,
                                ),
                              ),
                            ),
                            IconButton(
                              onPressed: () {
                                setState(() {
                                  showSettings = !showSettings;
                                });
                              },
                              icon: const Icon(Icons.settings),
                            ),
                          ],
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                              12, 0, 12, 12),
                          child: TextField(
                            controller: searchController,
                            onSubmitted: searchPlaces,
                            decoration: InputDecoration(
                              hintText: 'Search Dubai, Abu Dhabi...',
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: IconButton(
                                onPressed: () => searchPlaces(
                                  searchController.text,
                                ),
                                icon: const Icon(Icons.arrow_forward),
                              ),
                              filled: true,
                              fillColor: const Color(0xFF263541),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        if (searching)
                          const LinearProgressIndicator(),
                        if (searchResults.isNotEmpty)
                          SizedBox(
                            height: 210,
                            child: ListView.builder(
                              itemCount: searchResults.length,
                              itemBuilder: (context, index) {
                                final item = searchResults[index];
                                return ListTile(
                                  leading: const Icon(
                                    Icons.location_on,
                                    color: Colors.redAccent,
                                  ),
                                  title: Text(
                                    item['name'],
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onTap: () =>
                                      selectDestination(item),
                                );
                              },
                            ),
                          ),
                        if (showSettings)
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: [
                                Text(
                                  'Vehicle Height: ${vehicleHeight.toStringAsFixed(1)} m',
                                ),
                                Slider(
                                  value: vehicleHeight,
                                  min: 2,
                                  max: 6,
                                  onChanged: (value) {
                                    setState(() {
                                      vehicleHeight = value;
                                    });
                                  },
                                ),
                                Text(
                                  'Vehicle Weight: ${vehicleWeight.toStringAsFixed(1)} tonnes',
                                ),
                                Slider(
                                  value: vehicleWeight,
                                  min: 1,
                                  max: 60,
                                  onChanged: (value) {
                                    setState(() {
                                      vehicleWeight = value;
                                    });
                                  },
                                ),
                                const Text(
                                  'Truck restrictions are not yet '
                                  'enforced by this routing service.',
                                  style: TextStyle(
                                    color: Colors.orangeAccent,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                Align(
                  alignment: Alignment.centerRight,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Column(
                      children: [
                        mapButton(Icons.my_location, () {
                          if (locationReady) {
                            mapController.move(currentLocation, 16);
                          } else {
                            getCurrentLocation();
                          }
                        }),
                        mapButton(Icons.add, zoomIn),
                        mapButton(Icons.remove, zoomOut),
                      ],
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(16),
                  decoration: const BoxDecoration(
                    color: Color(0xFF17232D),
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(22),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(
                            Icons.gps_fixed,
                            color: Colors.greenAccent,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              status,
                              style: const TextStyle(fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Text(
                        instruction,
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      if (distanceText.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            'Distance: $distanceText  •  ETA: $durationText',
                            style: const TextStyle(
                              color: Colors.lightBlueAccent,
                            ),
                          ),
                        ),
                      const SizedBox(height: 14),
                      if (navigating)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: stopNavigation,
                            icon: const Icon(Icons.stop),
                            label: const Text('STOP NAVIGATION'),
                            style: FilledButton.styleFrom(
                              backgroundColor: Colors.red,
                              padding: const EdgeInsets.all(15),
                            ),
                          ),
                        )
                      else
                        Row(
                          children: [
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: loadingRoute
                                    ? null
                                    : calculateRoute,
                                icon: const Icon(Icons.alt_route),
                                label: Text(
                                  loadingRoute ? 'Loading...' : 'Route',
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: FilledButton.icon(
                                onPressed: loadingRoute
                                    ? null
                                    : startNavigation,
                                icon: const Icon(Icons.navigation),
                                label: const Text('Navigate'),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.green,
                                ),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
