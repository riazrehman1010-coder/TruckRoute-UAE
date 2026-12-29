
import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';
import 'package:url_launcher/url_launcher.dart';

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
        brightness: Brightness.light,
        scaffoldBackgroundColor: const Color(0xFFF5F7FA),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF1A73E8),
          brightness: Brightness.light,
        ),
        useMaterial3: true,
      ),
      home: const NavigationScreen(),
    );
  }
}

class NavigationScreen extends StatefulWidget {
  const NavigationScreen({super.key});

  @override
  State<NavigationScreen> createState() =>
      _NavigationScreenState();
}

class _NavigationScreenState extends State<NavigationScreen>
    with SingleTickerProviderStateMixin {
  final MapController mapController = MapController();
  final TextEditingController searchController =
      TextEditingController();
  final FlutterTts tts = FlutterTts();

  LatLng currentLocation = const LatLng(25.2048, 55.2708);
  LatLng? destination;

  LatLng? targetLocation;
  LatLng? previousLocation;

  List<LatLng> routePoints = [];
  List<Map<String, dynamic>> searchResults = [];

  StreamSubscription<Position>? locationSubscription;
  Timer? animationTimer;

  bool locationReady = false;
  bool searching = false;
  bool loadingRoute = false;
  bool navigating = false;
  bool showSettings = false;
  bool followLocation = true;

  double zoom = 14;
  double vehicleHeight = 4;
  double vehicleWeight = 20;

  String status = 'Connecting GPS...';
  String distanceText = '';
  String durationText = '';
  String instruction = 'Select your destination';

  @override
  void initState() {
    super.initState();
    setupVoice();
    getCurrentLocation();
  }

  Future<void> setupVoice() async {
    await tts.setLanguage('en-US');
    await tts.setSpeechRate(0.45);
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

      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
        ),
      );

      if (!mounted) return;

      currentLocation = LatLng(
        position.latitude,
        position.longitude,
      );

      targetLocation = currentLocation;

      setState(() {
        locationReady = true;
        status = 'GPS connected';
      });

      mapController.move(currentLocation, 16);
      startLiveLocation();
    } catch (e) {
      if (mounted) {
        setState(() => status = 'GPS connection error');
      }
    }
  }

  void startLiveLocation() {
    locationSubscription?.cancel();
    animationTimer?.cancel();

    locationSubscription =
        Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 0,
      ),
    ).listen((position) {
      targetLocation = LatLng(
        position.latitude,
        position.longitude,
      );

      previousLocation ??= currentLocation;
    });

    animationTimer = Timer.periodic(
      const Duration(milliseconds: 100),
      (_) {
        if (targetLocation == null || !mounted) return;

        final target = targetLocation!;
        final latDifference =
            target.latitude - currentLocation.latitude;
        final lonDifference =
            target.longitude - currentLocation.longitude;

        if (latDifference.abs() < 0.0000001 &&
            lonDifference.abs() < 0.0000001) {
          return;
        }

        setState(() {
          currentLocation = LatLng(
            currentLocation.latitude + latDifference * 0.45,
            currentLocation.longitude + lonDifference * 0.45,
          );
        });

        if (navigating && followLocation) {
          mapController.move(
            currentLocation,
            mapController.camera.zoom,
          );
        }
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
          'limit': '8',
          'countrycodes': 'ae',
          'addressdetails': '1',
        },
      );

      final response = await http.get(
        uri,
        headers: {'User-Agent': 'TruckRouteUAE/3.1', 'Accept-Language': 'en'},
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
      if (mounted) {
        setState(() => status = 'Search connection error');
      }
    }

    if (mounted) {
      setState(() => searching = false);
    }
  }


  Future<void> shareCurrentLocation() async {
    final message = 'My current location: https://www.google.com/maps/search/?api=1&query=${currentLocation.latitude},${currentLocation.longitude}';
    final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(message)}');
    try {
      final opened = await launchUrl(uri, mode: LaunchMode.externalApplication);
      if (!opened && mounted) {
        setState(() => status = 'Could not open WhatsApp');
      }
    } catch (_) {
      if (mounted) setState(() => status = 'WhatsApp is not available');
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

    mapController.move(point, 15);
    FocusScope.of(context).unfocus();
  }

  Future<void> calculateRoute() async {
    if (destination == null) {
      setState(() => status = 'Select destination first');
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
        throw Exception('Routing service unavailable');
      }

      final data = jsonDecode(response.body);
      final routes = data['routes'] as List;

      if (routes.isEmpty) {
        throw Exception('No route found');
      }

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
        loadingRoute = false;
        status = 'Route calculated';
        instruction = 'Route ready';
      });

      fitRoute();
    } catch (e) {
      if (mounted) {
        setState(() {
          loadingRoute = false;
          status = 'Route unavailable. Try again.';
        });
      }
    }
  }

  void fitRoute() {
    if (routePoints.isEmpty) return;

    mapController.fitCamera(
      CameraFit.bounds(
        bounds: LatLngBounds.fromPoints(routePoints),
        padding: const EdgeInsets.all(70),
      ),
    );

    zoom = mapController.camera.zoom;
  }

  Future<void> startNavigation() async {
    if (routePoints.isEmpty) {
      await calculateRoute();
    }

    if (!mounted || routePoints.isEmpty) return;

    setState(() {
      navigating = true;
      followLocation = true;
      instruction = 'Navigation started';
      status = 'Navigation active';
    });

    await tts.speak(
      'Navigation started. Follow the blue route.',
    );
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
    zoom = math.min(19, zoom + 1);
    mapController.move(mapController.camera.center, zoom);
  }

  void zoomOut() {
    zoom = math.max(3, zoom - 1);
    mapController.move(mapController.camera.center, zoom);
  }

  Widget mapButton(IconData icon, VoidCallback action) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: FloatingActionButton.small(
        heroTag: null,
        backgroundColor: Colors.white,
        onPressed: action,
        child: Icon(icon, color: const Color(0xFF1A73E8)),
      ),
    );
  }

  @override
  void dispose() {
    locationSubscription?.cancel();
    animationTimer?.cancel();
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
              initialZoom: 14,
              minZoom: 3,
              maxZoom: 19,
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture && navigating) {
                  followLocation = false;
                }
              },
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
                    'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.truckroute.uae',
                maxNativeZoom: 19,
                keepBuffer: 5,
                panBuffer: 2,
              ),

              if (routePoints.isNotEmpty)
                PolylineLayer(
                  polylines: [
                    Polyline(
                      points: routePoints,
                      strokeWidth: 10,
                      color: Colors.blue.withOpacity(0.20),
                    ),
                    Polyline(
                      points: routePoints,
                      strokeWidth: 6,
                      color: const Color(0xFF1A73E8),
                    ),
                  ],
                ),

              MarkerLayer(
                markers: [
                  Marker(
                    point: currentLocation,
                    width: 54,
                    height: 54,
                    child: Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.blue.withOpacity(0.15),
                        border: Border.all(
                          color: Colors.blue.withOpacity(0.35),
                          width: 3,
                        ),
                      ),
                      child: const Center(
                        child: Icon(
                          Icons.navigation,
                          color: Colors.blue,
                          size: 32,
                        ),
                      ),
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
                    '© OpenStreetMap contributors  © CARTO',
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
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(22),
                    elevation: 8,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Padding(
                              padding: EdgeInsets.all(12),
                              child: Icon(
                                Icons.local_shipping,
                                color: const Color(0xFF1A73E8),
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
                            IconButton(
                              tooltip: 'Share location on WhatsApp',
                              onPressed: shareCurrentLocation,
                              icon: const Icon(Icons.share, color: const Color(0xFF1A73E8)),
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
                              hintText: 'Search UAE places...',
                              hintStyle: const TextStyle(color: Color(0xFF5F6368)),
                              prefixIconColor: const Color(0xFF5F6368),
                              prefixIcon: const Icon(Icons.search),
                              suffixIcon: IconButton(
                                onPressed: () => searchPlaces(
                                  searchController.text,
                                ),
                                icon: const Icon(Icons.arrow_forward),
                              ),
                              filled: true,
                              fillColor: const Color(0xFFF1F3F4),
                              border: OutlineInputBorder(
                                borderRadius:
                                    BorderRadius.circular(14),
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
                                  'WARNING: This route does not check UAE truck/bus height, weight or road restrictions. Verify restrictions separately before driving.',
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
                          followLocation = true;
                          mapController.move(
                            currentLocation,
                            17,
                          );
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
                    color: Colors.white,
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
                            color: const Color(0xFF1A73E8),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              status,
                              style: const TextStyle(fontSize: 13, color: Color(0xFF5F6368)),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      Text(
                        instruction,
                        style: const TextStyle(
                          color: Colors.white,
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
                              color: Color(0xFF1A73E8),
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
                                  loadingRoute
                                      ? 'Loading...'
                                      : 'Route',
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
                                  backgroundColor: const Color(0xFF1A73E8),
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
