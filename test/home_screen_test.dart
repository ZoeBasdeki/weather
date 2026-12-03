import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';
import 'package:weather/models/place.dart';
import 'package:weather/services/geocoding_service.dart';
import 'package:weather/services/location_service.dart';
import 'package:weather/services/saved_places_service.dart';
import 'package:weather/services/weather_repository.dart';
import 'package:weather/ui/home_screen.dart';
import 'package:weather/ui/welcome_view.dart';

/// Records whether the app tried to read the location (which would show the
/// permission prompt on a real phone).
class _FakeLocation extends LocationService {
  _FakeLocation({this.granted = false});
  final bool granted;
  int requests = 0;

  @override
  Future<bool> hasPermission() async => granted;

  @override
  Future<Place> currentPlace() async {
    requests++;
    throw const LocationException(LocationFailure.denied);
  }
}

/// No network in tests: nothing cached, every fetch fails.
class _OfflineRepository extends WeatherRepository {
  final forgotten = <String>[];

  @override
  Future<ForecastResult?> loadCached(String placeId) async => null;

  @override
  Future<ForecastResult> fetch(Place place) async => throw Exception('offline');

  @override
  Future<void> forget(String placeId) async => forgotten.add(placeId);
}

const _athens = Place(name: 'Athens', latitude: 37.98, longitude: 23.73, country: 'Greece');

void main() {
  late SavedPlacesService saved;
  late _OfflineRepository repository;

  setUp(() {
    SharedPreferencesAsyncPlatform.instance = InMemorySharedPreferencesAsync.empty();
    saved = SavedPlacesService(prefs: SharedPreferencesAsync());
    repository = _OfflineRepository();
  });

  Future<void> pumpHome(WidgetTester tester, LocationService location) async {
    await tester.pumpWidget(MaterialApp(
      home: HomeScreen(
        repository: repository,
        location: location,
        geocoding: GeocodingService(),
        savedPlaces: saved,
        onThemeModeChanged: (_) {},
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('fresh install shows the welcome view and never asks for location',
      (tester) async {
    final location = _FakeLocation();
    await pumpHome(tester, location);

    expect(find.byType(WelcomeView), findsOneWidget);
    expect(find.text('Search for a city'), findsOneWidget);
    expect(location.requests, 0);
    expect(await saved.loadUseLocation(), isFalse);
  });

  testWidgets('"Use my location" adds the location page and only then asks',
      (tester) async {
    final location = _FakeLocation();
    await pumpHome(tester, location);

    await tester.tap(find.text('Use my location'));
    await tester.pumpAndSettle();

    expect(find.byType(WelcomeView), findsNothing);
    expect(find.widgetWithText(AppBar, 'My location'), findsOneWidget);
    expect(location.requests, 1);
    expect(find.text('Location permission denied'), findsOneWidget);
    expect(await saved.loadUseLocation(), isTrue);
  });

  testWidgets('an update with the permission already granted keeps "My location"',
      (tester) async {
    final location = _FakeLocation(granted: true);
    await pumpHome(tester, location);

    expect(find.widgetWithText(AppBar, 'My location'), findsOneWidget);
    expect(await saved.loadUseLocation(), isTrue);
  });

  testWidgets('turning location off shows the next city and forgets the last fix',
      (tester) async {
    await saved.save([_athens]);
    await saved.saveUseLocation(true);
    final location = _FakeLocation(granted: true);
    await pumpHome(tester, location);
    expect(find.widgetWithText(AppBar, 'My location'), findsOneWidget);

    await tester.tap(find.byTooltip('Turn off my location'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(AppBar, 'Athens'), findsOneWidget);
    expect(repository.forgotten, contains(Place.currentLocationId));
    expect(await saved.loadUseLocation(), isFalse);

    // Removing the last city brings back the welcome view.
    await tester.tap(find.byTooltip('Remove location'));
    await tester.pumpAndSettle();
    expect(find.byType(WelcomeView), findsOneWidget);
  });
}
