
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
  List<Map<String, dynamic>> routeSteps = [];
  List<Map<String, dynamic>> searchResults = [];
  int nextStepIndex = 0;
  double currentSpeedKmh = 0;
  double currentHeading = 0;
  String nextManeuverText = 'Select a destination to begin';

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

    locationSubscription = Geolocator.getPositionStream(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.bestForNavigation,
        distanceFilter: 3,
      ),
    ).listen((position) {
      if (!mounted) return;
      final next = LatLng(position.latitude, position.longitude);
      targetLocation = next;
      setState(() {
        previousLocation = currentLocation;
        currentLocation = next;
        currentSpeedKmh = (position.speed.isFinite ? position.speed : 0) * 3.6;
        currentHeading = position.heading.isFinite ? position.heading : currentHeading;
      });
      if (navigating) {
        updateNavigationGuidance(position);
      }
      if (navigating && followLocation) {
        mapController.move(next, mapController.camera.zoom);
      }
    });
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
      final legs = route['legs'] as List? ?? [];
      final parsedSteps = <Map<String, dynamic>>[];
      if (legs.isNotEmpty) {
        for (final step in (legs.first['steps'] as List? ?? [])) {
          final maneuver = step['maneuver'] as Map<String, dynamic>? ?? {};
          final location = maneuver['location'] as List? ?? [];
          if (location.length < 2) continue;
          parsedSteps.add({
            'point': LatLng(
              (location[1] as num).toDouble(),
              (location[0] as num).toDouble(),
            ),
            'text': buildManeuverText(maneuver, step['name']?.toString() ?? ''),
            'distance': (step['distance'] as num?)?.toDouble() ?? 0,
          });
        }
      }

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
        routeSteps = parsedSteps;
        nextStepIndex = 0;
        nextManeuverText = parsedSteps.isEmpty
            ? 'Follow the highlighted route'
            : parsedSteps.first['text'] as String;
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

  String buildManeuverText(Map<String, dynamic> maneuver, String road) {
    final type = maneuver['type']?.toString() ?? 'continue';
    final modifier = maneuver['modifier']?.toString() ?? '';
    final roadName = road.trim().isEmpty ? '' : ' onto $road';
    final action = switch (type) {
      'turn' => 'Turn $modifier$roadName',
      'new name' => 'Continue$roadName',
      'depart' => 'Head $modifier$roadName',
      'arrive' => 'You have arrived at your destination',
      'roundabout' || 'rotary' => 'Enter the roundabout$roadName',
      'merge' => 'Merge $modifier$roadName',
      'fork' => 'Keep $modifier$roadName',
      'on ramp' => 'Take the ramp$roadName',
      'off ramp' => 'Take the exit$roadName',
      'end of road' => 'At the end of the road, turn $modifier$roadName',
      _ => 'Continue$roadName',
    };
    return action.replaceAll(RegExp(r'\\s+'), ' ').trim();
  }

  void updateNavigationGuidance(Position position) {
    if (!navigating || routeSteps.isEmpty || nextStepIndex >= routeSteps.length) return;
    final step = routeSteps[nextStepIndex];
    final point = step['point'] as LatLng;
    final meters = Geolocator.distanceBetween(
      position.latitude,
      position.longitude,
      point.latitude,
      point.longitude,
    );
    if (meters <= 180 && nextStepIndex < routeSteps.length - 1) {
      nextStepIndex++;
      final next = routeSteps[nextStepIndex];
      final text = next['text'] as String;
      if (mounted) {
        setState(() => nextManeuverText = text);
      }
      tts.speak(text);
    } else if (meters <= 180 && nextStepIndex == routeSteps.length - 1) {
      if (mounted) setState(() => nextManeuverText = 'You are arriving at your destination');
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
      nextStepIndex = 0;
      if (routeSteps.isNotEmpty) {
        nextManeuverText = routeSteps.first['text'] as String;
      }
    });

    await tts.speak(
      routeSteps.isEmpty
          ? 'Navigation started. Follow the highlighted route.'
          : 'Navigation started. ' + nextManeuverText,
    );
  }

  Future<void> stopNavigation() async {
    setState(() {
      navigating = false;
      instruction = 'Navigation stopped';
      status = 'Navigation stopped';
      nextManeuverText = 'Navigation ended';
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
    const navy = Color(0xFF101C2C);
    const blue = Color(0xFF1677F2);
    const muted = Color(0xFF718096);
    return Scaffold(
      backgroundColor: const Color(0xFFEAF0F5),
      body: Stack(children: [
        Positioned.fill(
          child: FlutterMap(
            mapController: mapController,
            options: MapOptions(
              initialCenter: currentLocation,
              initialZoom: 15,
              minZoom: 3,
              maxZoom: 19,
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all),
              onPositionChanged: (camera, hasGesture) {
                if (hasGesture && navigating) followLocation = false;
              },
              onTap: (tapPosition, point) {
                setState(() {
                  destination = point;
                  routePoints = [];
                  instruction = 'Map destination selected';
                  status = 'Destination pin added';
                });
              },
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.truckroute.uae',
                maxNativeZoom: 20,
                keepBuffer: 8,
                panBuffer: 2,
                tileFadeInDuration: const Duration(milliseconds: 180),
                tileFadeOutDuration: const Duration(milliseconds: 100),
              ),
              if (routePoints.isNotEmpty)
                PolylineLayer(polylines: [
                  Polyline(points: routePoints, strokeWidth: 12, color: Colors.white),
                  Polyline(points: routePoints, strokeWidth: 7, color: blue),
                ]),
              MarkerLayer(markers: [
                Marker(
                  point: currentLocation,
                  width: 54,
                  height: 54,
                  child: Transform.rotate(
                    angle: currentHeading * math.pi / 180,
                    child: Container(
                      decoration: BoxDecoration(color: blue.withOpacity(0.16), shape: BoxShape.circle),
                      child: Center(child: Container(
                        width: 22,
                        height: 22,
                        decoration: BoxDecoration(
                          color: blue,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 4),
                          boxShadow: const [BoxShadow(color: Color(0x44334455), blurRadius: 8, spreadRadius: 2)],
                        ),
                      )),
                    ),
                  ),
                ),
                if (destination != null)
                  Marker(point: destination!, width: 46, height: 54, alignment: Alignment.topCenter,
                    child: const Icon(Icons.location_on, color: Color(0xFFE53935), size: 46)),
              ]),
              RichAttributionWidget(
                alignment: AttributionAlignment.bottomLeft,
                attributions: [TextSourceAttribution('© OpenStreetMap contributors © CARTO')],
              ),
            ],
          ),
        ),
        SafeArea(child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
            child: Material(
              color: Colors.white,
              elevation: 7,
              shadowColor: const Color(0x220D2138),
              borderRadius: BorderRadius.circular(22),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 10, 8),
                  child: Row(children: [
                    Container(width: 42, height: 42,
                      decoration: BoxDecoration(color: navy, borderRadius: BorderRadius.circular(13)),
                      child: const Icon(Icons.local_shipping_rounded, color: Colors.white, size: 25)),
                    const SizedBox(width: 11),
                    const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('TRUCKROUTE', style: TextStyle(color: navy, fontSize: 16, fontWeight: FontWeight.w900, letterSpacing: 1)),
                      Text('UNITED ARAB EMIRATES', style: TextStyle(color: muted, fontSize: 9, fontWeight: FontWeight.w700, letterSpacing: 1.2)),
                    ])),
                    _headerAction(Icons.tune_rounded, () => setState(() => showSettings = !showSettings)),
                    _headerAction(Icons.share_rounded, shareCurrentLocation),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 2, 12, 12),
                  child: TextField(
                    controller: searchController,
                    textInputAction: TextInputAction.search,
                    onSubmitted: searchPlaces,
                    decoration: InputDecoration(
                      hintText: 'Where do you want to go?',
                      hintStyle: const TextStyle(color: Color(0xFF8995A4), fontSize: 14),
                      prefixIcon: const Icon(Icons.search_rounded, color: blue),
                      suffixIcon: IconButton(onPressed: () => searchPlaces(searchController.text),
                        icon: const Icon(Icons.arrow_forward_rounded, color: blue)),
                      filled: true,
                      fillColor: const Color(0xFFF2F5F8),
                      contentPadding: const EdgeInsets.symmetric(vertical: 15),
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(15), borderSide: BorderSide.none),
                    ),
                  ),
                ),
                if (searching) const LinearProgressIndicator(minHeight: 2),
                if (searchResults.isNotEmpty)
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 220),
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: searchResults.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final item = searchResults[index];
                        return ListTile(dense: true, leading: const Icon(Icons.place_rounded, color: blue),
                          title: Text(item['name'], maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                          onTap: () => selectDestination(item));
                      },
                    ),
                  ),
                if (showSettings)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      const Divider(),
                      const Text('VEHICLE PROFILE', style: TextStyle(color: navy, fontWeight: FontWeight.w800, letterSpacing: 0.8)),
                      Text('Vehicle height: ' + vehicleHeight.toStringAsFixed(1) + ' m'),
                      Slider(value: vehicleHeight, min: 2, max: 6, onChanged: (v) => setState(() => vehicleHeight = v)),
                      Text('Vehicle weight: ' + vehicleWeight.toStringAsFixed(1) + ' tonnes'),
                      Slider(value: vehicleWeight, min: 1, max: 60, onChanged: (v) => setState(() => vehicleWeight = v)),
                      const Text('Profile is not yet connected to verified UAE truck restriction routing.', style: TextStyle(color: Color(0xFFB45309), fontSize: 11)),
                    ]),
                  ),
              ]),
            ),
          ),
          const Spacer(),
          Padding(padding: const EdgeInsets.only(right: 14, bottom: 12),
            child: Align(alignment: Alignment.centerRight, child: Column(children: [
              _mapControl(Icons.my_location_rounded, () { followLocation = true; mapController.move(currentLocation, 17); }),
              const SizedBox(height: 9),
              _mapControl(Icons.add_rounded, zoomIn),
              const SizedBox(height: 9),
              _mapControl(Icons.remove_rounded, zoomOut),
            ]))),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
            decoration: const BoxDecoration(color: Colors.white,
              borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
              boxShadow: [BoxShadow(color: Color(0x1A14283D), blurRadius: 18, offset: Offset(0, -5))]),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Center(child: Container(width: 38, height: 4,
                decoration: BoxDecoration(color: const Color(0xFFD8E0E8), borderRadius: BorderRadius.circular(4)))),
              const SizedBox(height: 13),
              Row(children: [
                Container(width: 38, height: 38,
                  decoration: BoxDecoration(color: const Color(0xFFEAF3FF), borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.gps_fixed_rounded, color: blue)),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(navigating ? 'NAVIGATION ACTIVE' : 'READY TO DRIVE',
                    style: const TextStyle(color: navy, fontWeight: FontWeight.w900, fontSize: 13, letterSpacing: 0.7)),
                  Text(status, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: muted, fontSize: 11)),
                ])),
                if (locationReady) const Row(children: [
                  Icon(Icons.circle, color: Color(0xFF16A36A), size: 8), SizedBox(width: 5),
                  Text('GPS', style: TextStyle(color: Color(0xFF16845A), fontSize: 11, fontWeight: FontWeight.w800)),
                ]),
              ]),
              const SizedBox(height: 12),
              if (navigating) ...[
                Text(nextManeuverText, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: navy, fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 7),
                Row(children: [
                  const Icon(Icons.speed_rounded, color: blue, size: 18),
                  const SizedBox(width: 5),
                  Text(currentSpeedKmh.toStringAsFixed(0) + ' km/h',
                    style: const TextStyle(color: navy, fontSize: 14, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 14),
                  const Icon(Icons.navigation_rounded, color: muted, size: 16),
                  const SizedBox(width: 4),
                  Text(currentHeading.toStringAsFixed(0) + '°',
                    style: const TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w700)),
                ]),
              ] else
                Text(instruction, style: const TextStyle(color: navy, fontSize: 17, fontWeight: FontWeight.w800)),
              if (distanceText.isNotEmpty)
                Padding(padding: const EdgeInsets.only(top: 6), child: Row(children: [
                  const Icon(Icons.route_rounded, size: 16, color: muted), const SizedBox(width: 5),
                  Text(distanceText, style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                  const SizedBox(width: 14),
                  const Icon(Icons.schedule_rounded, size: 16, color: muted), const SizedBox(width: 5),
                  Text(durationText, style: const TextStyle(color: navy, fontWeight: FontWeight.w700)),
                ])),
              const SizedBox(height: 15),
              if (navigating)
                SizedBox(width: double.infinity, height: 52,
                  child: FilledButton.icon(onPressed: stopNavigation, icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('END NAVIGATION'),
                    style: FilledButton.styleFrom(backgroundColor: const Color(0xFFD92D20),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)))))
              else
                Row(children: [
                  Expanded(child: SizedBox(height: 52,
                    child: OutlinedButton.icon(
                      onPressed: loadingRoute ? null : calculateRoute,
                      icon: loadingRoute ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.alt_route_rounded),
                      label: Text(loadingRoute ? 'ROUTING' : 'PREVIEW ROUTE'),
                      style: OutlinedButton.styleFrom(foregroundColor: navy, side: const BorderSide(color: Color(0xFFD7E0E9)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)))))),
                  const SizedBox(width: 10),
                  Expanded(child: SizedBox(height: 52,
                    child: FilledButton.icon(onPressed: loadingRoute ? null : startNavigation,
                      icon: const Icon(Icons.navigation_rounded), label: const Text('START'),
                      style: FilledButton.styleFrom(backgroundColor: blue,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)))))),
                ]),
              const SizedBox(height: 8),
              const Text('Map data © OpenStreetMap contributors · Routing is not truck-restriction aware',
                textAlign: TextAlign.center, style: TextStyle(color: Color(0xFF98A3AF), fontSize: 9)),
            ]),
          ),
        ])),
      ]),
    );
  }

  Widget _headerAction(IconData icon, VoidCallback onTap) => IconButton(
    onPressed: onTap,
    visualDensity: VisualDensity.compact,
    style: IconButton.styleFrom(backgroundColor: const Color(0xFFF1F5F9), foregroundColor: const Color(0xFF344054)),
    icon: Icon(icon, size: 20),
  );

  Widget _mapControl(IconData icon, VoidCallback onTap) => Material(
    color: Colors.white, elevation: 5, shadowColor: const Color(0x220D2138),
    borderRadius: BorderRadius.circular(15),
    child: InkWell(onTap: onTap, borderRadius: BorderRadius.circular(15),
      child: SizedBox(width: 46, height: 46, child: Icon(icon, color: const Color(0xFF344054), size: 21))),
  );
}
