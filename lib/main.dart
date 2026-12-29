
import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_tts/flutter_tts.dart';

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
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF008577),
        ),
        scaffoldBackgroundColor: const Color(0xFFF5F7F6),
      ),
      home: const MapHome(),
    );
  }
}

class Place {
  final String name;
  final LatLng point;

  Place(this.name, this.point);
}

class MapHome extends StatefulWidget {
  const MapHome({super.key});

  @override
  State<MapHome> createState() => _MapHomeState();
}

class _MapHomeState extends State<MapHome> {
  final MapController mapController = MapController();
  final TextEditingController searchController = TextEditingController();
  final TextEditingController heightController =
      TextEditingController(text: '4.0');
  final TextEditingController weightController =
      TextEditingController(text: '20');

  final FlutterTts tts = FlutterTts();

  static const Color green = Color(0xFF008577);

  LatLng currentLocation = const LatLng(25.2048, 55.2708);
  LatLng? startLocation;
  LatLng? destination;

  StreamSubscription<Position>? positionSubscription;

  List<LatLng> routePoints = [];
  List<Place> searchResults = [];

  bool gpsReady = false;
  bool searching = false;
  bool navigating = false;
  bool voiceEnabled = true;
  bool truckMode = true;
  bool selectingStart = true;
  bool showVehicleSettings = false;

  String vehicleType = 'Heavy Truck';
  String routeMessage = 'Search destination to start your journey';
  String currentInstruction = '';
  String searchError = '';

  List<String> routeInstructions = [];
  int instructionIndex = 0;

  @override
  void initState() {
    super.initState();
    startGpsTracking();
    tts.setLanguage('en-US');
    tts.setSpeechRate(0.48);
  }

  @override
  void dispose() {
    positionSubscription?.cancel();
    searchController.dispose();
    heightController.dispose();
    weightController.dispose();
    tts.stop();
    super.dispose();
  }

  Future<void> startGpsTracking() async {
    try {
      bool serviceEnabled =
          await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        setState(() => routeMessage = 'Please enable GPS');
        return;
      }

      LocationPermission permission =
          await Geolocator.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => routeMessage = 'Location permission required');
        return;
      }

      final firstPosition = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
        ),
      );

      updatePosition(firstPosition);

      await positionSubscription?.cancel();

      positionSubscription = Geolocator.getPositionStream(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.bestForNavigation,
          distanceFilter: 5,
        ),
      ).listen(
        updatePosition,
        onError: (error) {
          if (mounted) {
            setState(() => routeMessage = 'GPS tracking error');
          }
        },
      );

      if (mounted) {
        setState(() {
          gpsReady = true;
          routeMessage = 'GPS tracking active';
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() => routeMessage = 'Unable to get GPS location');
      }
    }
  }

  void updatePosition(Position position) {
    final newPoint = LatLng(position.latitude, position.longitude);

    if (!mounted) return;

    setState(() {
      currentLocation = newPoint;
      gpsReady = true;
    });

    if (navigating) {
      mapController.move(newPoint, 16);

      checkNavigationProgress(newPoint);
    }
  }

  Future<void> goToMyLocation() async {
    if (!gpsReady) {
      await startGpsTracking();
    }

    mapController.move(currentLocation, 16);

    if (mounted) {
      setState(() {
        routeMessage = 'Your current location';
      });
    }
  }

  Future<List<Place>> searchPlaces(String query) async {
    final coordinatePattern = RegExp(
      r'^\s*(-?\d+\.?\d*)\s*,\s*(-?\d+\.?\d*)\s*$',
    );

    final match = coordinatePattern.firstMatch(query);

    if (match != null) {
      final lat = double.tryParse(match.group(1)!);
      final lon = double.tryParse(match.group(2)!);

      if (lat != null &&
          lon != null &&
          lat >= 22 && lat <= 27 &&
          lon >= 51 && lon <= 57) {
        return [Place('Selected coordinates', LatLng(lat, lon))];
      }
    }

    final encoded = Uri.encodeComponent(query);

    // First search service: Nominatim
    try {
      final uri = Uri.parse(
        'https://nominatim.openstreetmap.org/search'
        '?q=$encoded&format=jsonv2&limit=8&countrycodes=ae',
      );

      final response = await http.get(
        uri,
        headers: {
          'User-Agent': 'TruckRouteUAE/3.0',
          'Accept-Language': 'en',
        },
      ).timeout(const Duration(seconds: 12));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as List;

        final results = data.map((item) {
          final lat = double.parse(item['lat'].toString());
          final lon = double.parse(item['lon'].toString());

          return Place(
            item['display_name'].toString(),
            LatLng(lat, lon),
          );
        }).toList();

        if (results.isNotEmpty) return results;
      }
    } catch (_) {}

    // Backup search service: Photon
    try {
      final uri = Uri.parse(
        'https://photon.komoot.io/api/?q=$encoded&limit=8',
      );

      final response = await http.get(uri).timeout(
        const Duration(seconds: 12),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final features = data['features'] as List;

        final results = <Place>[];

        for (final item in features) {
          final properties = item['properties'];
          final country = properties['country']?.toString() ?? '';

          if (country.isNotEmpty &&
              !country.toLowerCase().contains('united arab emirates') &&
              !country.toLowerCase().contains('uae')) {
            continue;
          }

          final coordinates =
              item['geometry']['coordinates'] as List;

          final lon = (coordinates[0] as num).toDouble();
          final lat = (coordinates[1] as num).toDouble();

          final name = [
            properties['name'],
            properties['city'],
            properties['state'],
            country,
          ].where((x) => x != null && x.toString().isNotEmpty)
              .join(', ');

          if (name.isNotEmpty) {
            results.add(Place(name, LatLng(lat, lon)));
          }
        }

        return results;
      }
    } catch (_) {}

    return [];
  }

  Future<void> performSearch() async {
    final query = searchController.text.trim();

    if (query.isEmpty) return;

    FocusScope.of(context).unfocus();

    setState(() {
      searching = true;
      searchError = '';
      searchResults = [];
    });

    final results = await searchPlaces(query);

    if (!mounted) return;

    setState(() {
      searching = false;
      searchResults = results;

      if (results.isEmpty) {
        searchError = 'No results found. Check internet or try another name.';
      }
    });
  }

  void selectPlace(Place place) {
    setState(() {
      if (selectingStart) {
        startLocation = place.point;
        routeMessage = 'Start location selected';
      } else {
        destination = place.point;
        routeMessage = 'Destination selected';
      }

      searchController.text = place.name;
      searchResults = [];
    });

    mapController.move(place.point, 15);
  }

  void handleMapTap(LatLng point) {
    setState(() {
      if (selectingStart) {
        startLocation = point;
        routeMessage = 'Start point selected on map';
      } else {
        destination = point;
        routeMessage = 'Destination selected on map';
      }
    });
  }

  Future<void> findRoute() async {
    if (destination == null) {
      setState(() => routeMessage = 'Please select destination first');
      return;
    }

    final start = startLocation ?? currentLocation;
    final end = destination!;

    setState(() {
      searching = true;
      routeMessage = 'Finding route...';
      routePoints = [];
      routeInstructions = [];
    });

    try {
      final url = Uri.parse(
        'https://router.project-osrm.org/route/v1/driving/'
        '${start.longitude},${start.latitude};'
        '${end.longitude},${end.latitude}'
        '?overview=full&geometries=geojson&steps=true',
      );

      final response = await http.get(url).timeout(
        const Duration(seconds: 25),
      );

      if (response.statusCode != 200) {
        throw Exception('Route service unavailable');
      }

      final data = jsonDecode(response.body);

      if (data['code'] != 'Ok' ||
          (data['routes'] as List).isEmpty) {
        throw Exception('No route found');
      }

      final route = data['routes'][0];
      final coordinates =
          route['geometry']['coordinates'] as List;

      final points = coordinates.map((coordinate) {
        return LatLng(
          (coordinate[1] as num).toDouble(),
          (coordinate[0] as num).toDouble(),
        );
      }).toList();

      final instructions = <String>[];
      final legs = route['legs'] as List;

      for (final leg in legs) {
        for (final step in leg['steps']) {
          final name = step['name']?.toString() ?? '';
          final maneuver = step['maneuver'];
          final type = maneuver['type']?.toString() ?? 'continue';
          final modifier = maneuver['modifier']?.toString() ?? '';

          String instruction = type.replaceAll('_', ' ');

          if (modifier.isNotEmpty) {
            instruction += ' $modifier';
          }

          if (name.isNotEmpty) {
            instruction += ' onto $name';
          }

          instructions.add(instruction);
        }
      }

      if (!mounted) return;

      setState(() {
        routePoints = points;
        routeInstructions = instructions;
        searching = false;

        final distanceKm =
            (route['distance'] as num).toDouble() / 1000;

        final durationMin =
            (route['duration'] as num).toDouble() / 60;

        routeMessage =
            '${distanceKm.toStringAsFixed(1)} km • '
            '${durationMin.round()} min (estimated)';
      });

      if (points.isNotEmpty) {
        mapController.move(
          points[points.length ~/ 2],
          11,
        );
      }
    } catch (e) {
      if (!mounted) return;

      setState(() {
        searching = false;
        routeMessage = 'Could not find route. Try again.';
      });
    }
  }

  Future<void> startNavigation() async {
    if (routePoints.isEmpty) {
      await findRoute();
      if (routePoints.isEmpty) return;
    }

    setState(() {
      navigating = true;
      instructionIndex = 0;

      currentInstruction = routeInstructions.isNotEmpty
          ? routeInstructions.first
          : 'Continue to destination';
    });

    if (voiceEnabled) {
      await tts.speak(currentInstruction);
    }

    await goToMyLocation();
  }

  void checkNavigationProgress(LatLng position) {
    if (!navigating || routePoints.isEmpty) return;

    double nearestDistance = double.infinity;
    int nearestIndex = 0;

    for (int i = 0; i < routePoints.length; i++) {
      final distance = Geolocator.distanceBetween(
        position.latitude,
        position.longitude,
        routePoints[i].latitude,
        routePoints[i].longitude,
      );

      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearestIndex = i;
      }
    }

    if (routeInstructions.isNotEmpty &&
        nearestIndex > instructionIndex &&
        instructionIndex < routeInstructions.length - 1) {
      instructionIndex++;

      currentInstruction =
          routeInstructions[instructionIndex];

      if (voiceEnabled) {
        tts.speak(currentInstruction);
      }

      if (mounted) setState(() {});
    }
  }

  void stopNavigation() {
    setState(() {
      navigating = false;
      currentInstruction = '';
      routeMessage = 'Navigation stopped';
    });

    tts.stop();
  }

  void clearRoute() {
    setState(() {
      destination = null;
      startLocation = null;
      routePoints = [];
      routeInstructions = [];
      navigating = false;
      routeMessage = 'Search destination to start your journey';
    });

    tts.stop();
  }

  Widget roundButton(IconData icon, VoidCallback onTap) {
    return Material(
      color: Colors.white,
      elevation: 3,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Icon(icon, color: green, size: 25),
        ),
      ),
    );
  }

  Widget searchBox() {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(15),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.12),
                blurRadius: 10,
              ),
            ],
          ),
          child: Row(
            children: [
              const Icon(Icons.search, color: green, size: 27),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: searchController,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => performSearch(),
                  decoration: const InputDecoration(
                    hintText: 'Search Dubai, Abu Dhabi, UAE...',
                    border: InputBorder.none,
                  ),
                ),
              ),
              IconButton(
                onPressed: searching ? null : performSearch,
                icon: searching
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.arrow_forward, color: green),
              ),
            ],
          ),
        ),

        if (searchError.isNotEmpty)
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              searchError,
              style: const TextStyle(color: Colors.red),
            ),
          ),

        if (searchResults.isNotEmpty)
          Container(
            constraints: const BoxConstraints(maxHeight: 220),
            margin: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: searchResults.length,
              itemBuilder: (context, index) {
                final place = searchResults[index];

                return ListTile(
                  leading: const Icon(
                    Icons.location_on,
                    color: green,
                  ),
                  title: Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () => selectPlace(place),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget actionButton(
    String text,
    IconData icon,
    VoidCallback onTap,
  ) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, color: green),
      label: Text(
        text,
        style: const TextStyle(
          color: green,
          fontWeight: FontWeight.bold,
        ),
      ),
      style: OutlinedButton.styleFrom(
        side: const BorderSide(color: green),
        padding: const EdgeInsets.symmetric(
          horizontal: 13,
          vertical: 12,
        ),
      ),
    );
  }

  Widget vehicleSettings() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Vehicle profile',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          value: vehicleType,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            labelText: 'Vehicle type',
          ),
          items: [
            'Car',
            'SUV',
            'Pickup',
            'Light Truck',
            'Heavy Truck',
            '10/12 Wheel Truck',
            'Trailer',
            'Heavy Bus',
            'School Bus',
            'Passenger Coach',
          ].map((type) {
            return DropdownMenuItem(
              value: type,
              child: Text(type),
            );
          }).toList(),
          onChanged: (value) {
            if (value != null) {
              setState(() {
                vehicleType = value;
                truckMode = value != 'Car' &&
                    value != 'SUV' &&
                    value != 'Pickup';
              });
            }
          },
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: heightController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Height (metres)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: weightController,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Weight (tonnes)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        const Text(
          'Vehicle settings are saved in the interface. '
          'The public routing service below does not enforce '
          'UAE truck height, weight or road restrictions.',
          style: TextStyle(fontSize: 11, color: Colors.red),
        ),
      ],
    );
  }

  Widget bottomPanel() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
      decoration: const BoxDecoration(
        color: Color(0xFFF8FBFA),
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(22),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(5),
                ),
              ),
            ),
            const SizedBox(height: 12),

            searchBox(),

            const SizedBox(height: 10),

            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                actionButton(
                  'Use GPS',
                  Icons.my_location,
                  goToMyLocation,
                ),
                actionButton(
                  'Pick start',
                  Icons.flag,
                  () {
                    setState(() {
                      selectingStart = true;
                      routeMessage = 'Tap map to select start';
                    });
                  },
                ),
                actionButton(
                  'Pick destination',
                  Icons.place,
                  () {
                    setState(() {
                      selectingStart = false;
                      routeMessage = 'Tap map to select destination';
                    });
                  },
                ),
                actionButton(
                  'Vehicle',
                  Icons.local_shipping,
                  () {
                    setState(() {
                      showVehicleSettings = !showVehicleSettings;
                    });
                  },
                ),
              ],
            ),

            if (showVehicleSettings) ...[
              const SizedBox(height: 12),
              vehicleSettings(),
            ],

            const SizedBox(height: 10),

            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Voice navigation',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                ),
                Switch(
                  value: voiceEnabled,
                  activeColor: green,
                  onChanged: (value) {
                    setState(() => voiceEnabled = value);
                  },
                ),
              ],
            ),

            const SizedBox(height: 4),

            Text(
              routeMessage,
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: green,
              ),
            ),

            const SizedBox(height: 10),

            if (navigating) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: green,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  currentInstruction,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],

            SizedBox(
              width: double.infinity,
              height: 54,
              child: ElevatedButton.icon(
                onPressed: searching
                    ? null
                    : navigating
                        ? stopNavigation
                        : routePoints.isEmpty
                            ? findRoute
                            : startNavigation,
                icon: Icon(
                  navigating ? Icons.stop : Icons.navigation,
                ),
                label: Text(
                  navigating
                      ? 'Stop Navigation'
                      : routePoints.isEmpty
                          ? 'Find Route'
                          : 'Start Navigation',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 17,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: green,
                  foregroundColor: Colors.white,
                ),
              ),
            ),

            if (routePoints.isNotEmpty && !navigating)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: clearRoute,
                  icon: const Icon(Icons.clear),
                  label: const Text('Clear route'),
                ),
              ),

            const SizedBox(height: 5),
            const Text(
              'Map data © OpenStreetMap contributors. '
              'Public route service is car-based and is NOT '
              'a verified legal truck route.',
              style: TextStyle(
                fontSize: 10,
                color: Colors.black54,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Column(
        children: [
          Expanded(
            child: Stack(
              children: [
                FlutterMap(
                  mapController: mapController,
                  options: MapOptions(
                    initialCenter: currentLocation,
                    initialZoom: 12,
                    onTap: (tapPosition, point) {
                      handleMapTap(point);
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
                            Icons.navigation,
                            color: Colors.blue,
                            size: 35,
                          ),
                        ),

                        if (startLocation != null)
                          Marker(
                            point: startLocation!,
                            width: 42,
                            height: 42,
                            child: const Icon(
                              Icons.trip_origin,
                              color: Colors.green,
                              size: 32,
                            ),
                          ),

                        if (destination != null)
                          Marker(
                            point: destination!,
                            width: 45,
                            height: 45,
                            child: const Icon(
                              Icons.location_on,
                              color: Colors.red,
                              size: 42,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),

                Positioned(
                  top: MediaQuery.of(context).padding.top + 8,
                  left: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 15,
                      vertical: 13,
                    ),
                    decoration: BoxDecoration(
                      color: green,
                      borderRadius: BorderRadius.circular(14),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 8,
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.local_shipping,
                          color: Colors.white,
                          size: 28,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'TruckRoute UAE',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 21,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Icon(
                          gpsReady
                              ? Icons.gps_fixed
                              : Icons.gps_not_fixed,
                          color: Colors.white,
                        ),
                      ],
                    ),
                  ),
                ),

                Positioned(
                  right: 14,
                  top: 85,
                  child: Column(
                    children: [
                      roundButton(Icons.my_location, goToMyLocation),
                      const SizedBox(height: 10),
                      roundButton(Icons.add, () {
                        mapController.move(
                          mapController.camera.center,
                          mapController.camera.zoom + 1,
                        );
                      }),
                      const SizedBox(height: 8),
                      roundButton(Icons.remove, () {
                        mapController.move(
                          mapController.camera.center,
                          mapController.camera.zoom - 1,
                        );
                      }),
                    ],
                  ),
                ),

                if (navigating)
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 75,
                    left: 12,
                    right: 75,
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: green,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        currentInstruction,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          bottomPanel(),
        ],
      ),
    );
  }
}
