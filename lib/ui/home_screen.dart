import 'package:flutter/material.dart';

import '../models/place.dart';
import '../services/geocoding_service.dart';
import '../services/location_service.dart';
import '../services/saved_places_service.dart';
import '../services/weather_repository.dart';
import 'about_screen.dart';
import 'forecast_page.dart';
import 'search_screen.dart';
import 'welcome_view.dart';

/// Swipeable forecast pages: the device location first (only if the user
/// turned it on), then each saved place. With no pages at all, a welcome view
/// offers city search first and location second.
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.repository,
    required this.location,
    required this.geocoding,
    required this.savedPlaces,
    required this.onThemeModeChanged,
  });

  final WeatherRepository repository;
  final LocationService location;
  final GeocodingService geocoding;
  final SavedPlacesService savedPlaces;

  /// Called with the mode to switch to when the light/dark button is tapped.
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// Null until the saved places have loaded (the initial page depends on them).
  PageController? _pages;
  List<Place> _saved = const [];
  bool _useLocation = false;
  int _page = 0;

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  /// Reopen on the page that was shown last.
  Future<void> _init() async {
    final saved = await widget.savedPlaces.load();
    final lastShown = await widget.savedPlaces.loadLastShown();
    var useLocation = await widget.savedPlaces.loadUseLocation();
    if (useLocation == null) {
      // No choice stored yet. Someone updating from before 1.0.3 who already
      // granted the permission keeps their "My location" page; everyone else
      // starts without it and is never asked until they choose it.
      useLocation = await widget.location.hasPermission();
      await widget.savedPlaces.saveUseLocation(useLocation);
    }
    if (!mounted) return;
    final offset = useLocation ? 1 : 0;
    final page = useLocation && lastShown == Place.currentLocationId
        ? 0
        // indexWhere gives -1 when not found, which falls back to the first page.
        : (saved.indexWhere((p) => p.id == lastShown) + offset).clamp(0, saved.length);
    setState(() {
      _saved = saved;
      _useLocation = useLocation!;
      _page = page;
      _pages = PageController(initialPage: page);
    });
  }

  /// Number of pages before the saved places: 1 for "My location", else 0.
  int get _offset => _useLocation ? 1 : 0;

  int get _pageCount => _saved.length + _offset;

  bool _isLocationPage(int page) => _useLocation && page == 0;

  String _idAt(int page) =>
      _isLocationPage(page) ? Place.currentLocationId : _saved[page - _offset].id;

  String _titleAt(int page) {
    if (page >= _pageCount) return 'Weather Z';
    return _isLocationPage(page) ? 'My location' : _saved[page - _offset].name;
  }

  void _onPageChanged(int page) {
    setState(() => _page = page);
    widget.savedPlaces.saveLastShown(_idAt(page));
  }

  /// Shows [page], once the PageView has rebuilt with the current page list.
  void _goTo(int page) {
    setState(() => _page = page);
    if (page < _pageCount) widget.savedPlaces.saveLastShown(_idAt(page));
    final pages = _pages;
    if (pages != null && !pages.hasClients) {
      // The PageView isn't on screen (the welcome view was): start it on [page].
      pages.dispose();
      _pages = PageController(initialPage: page);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final pages = _pages;
      if (pages != null && pages.hasClients) pages.jumpToPage(page);
    });
  }

  Future<void> _setSaved(List<Place> places) async {
    setState(() => _saved = places);
    try {
      await widget.savedPlaces.save(places);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Could not save locations')));
    }
  }

  /// Adds the searched city as a page (unless it already has one) and shows it.
  Future<void> _openSearch() async {
    final place = await Navigator.of(context).push<Place>(
      MaterialPageRoute(builder: (_) => SearchScreen(geocoding: widget.geocoding)),
    );
    if (place == null || !mounted) return;
    var index = _saved.indexWhere((p) => p.id == place.id);
    if (index == -1) {
      index = _saved.length;
      _setSaved([..._saved, place]);
    }
    _goTo(index + _offset);
  }

  /// Turns the "My location" page on (and shows it) or off. Permission is only
  /// requested once that page loads, so never before the user chose this.
  void _setUseLocation(bool enabled) {
    if (enabled == _useLocation) return;
    final page = enabled ? 0 : (_page > 0 ? _page - 1 : 0);
    if (!enabled) {
      // A "location denied" message from that page shouldn't outlive it.
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      // Don't keep the last fix's coordinates once location is off.
      widget.repository.forget(Place.currentLocationId);
    }
    setState(() => _useLocation = enabled);
    widget.savedPlaces.saveUseLocation(enabled);
    _goTo(page);
  }

  void _remove(Place place) {
    final index = _saved.indexWhere((p) => p.id == place.id);
    if (index == -1) return;
    final removedPage = index + _offset;
    // Keep showing the same place; if it was the removed one, show the page before it.
    final page = _page >= removedPage && _page > 0 ? _page - 1 : _page;
    _setSaved([..._saved]..removeAt(index));
    widget.repository.forget(place.id);
    _goTo(page);

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('Removed ${place.name}'),
      // A snackbar with an action stays up forever by default; let this one time out.
      persist: false,
      action: SnackBarAction(
        label: 'Undo',
        onPressed: () {
          if (!mounted || _saved.any((p) => p.id == place.id)) return;
          final at = index.clamp(0, _saved.length);
          _setSaved([..._saved]..insert(at, place));
          _goTo(at + _offset);
        },
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pages = _pages;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final onPlace = _page >= _offset && _page < _pageCount;
    return Scaffold(
      appBar: AppBar(
        title: Text(_titleAt(_page)),
        actions: [
          if (_isLocationPage(_page))
            IconButton(
              tooltip: 'Turn off my location',
              icon: const Icon(Icons.location_off_outlined),
              onPressed: () => _setUseLocation(false),
            )
          else if (onPlace)
            IconButton(
              tooltip: 'Remove location',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _remove(_saved[_page - _offset]),
            ),
          // Smaller than the other actions, so the title keeps its room.
          IconButton(
            tooltip: dark ? 'Light mode' : 'Dark mode',
            visualDensity: VisualDensity.compact,
            iconSize: 20,
            icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
            onPressed: () =>
                widget.onThemeModeChanged(dark ? ThemeMode.light : ThemeMode.dark),
          ),
          IconButton(
            tooltip: 'Add city',
            icon: const Icon(Icons.search),
            onPressed: _openSearch,
          ),
          IconButton(
            tooltip: 'About',
            icon: const Icon(Icons.info_outline),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const AboutScreen()),
            ),
          ),
        ],
      ),
      drawer: _buildDrawer(),
      body: pages == null
          ? const SizedBox.shrink()
          : _pageCount == 0
              ? WelcomeView(
                  onSearch: _openSearch,
                  onUseLocation: () => _setUseLocation(true),
                )
              : PageView(
                  controller: pages,
                  onPageChanged: _onPageChanged,
                  children: [
                    // Keys keep each page's state when places are added or removed.
                    if (_useLocation)
                      ForecastPage(
                        key: const ValueKey(Place.currentLocationId),
                        place: null,
                        repository: widget.repository,
                        location: widget.location,
                        onSearch: _openSearch,
                        active: _page == 0,
                      ),
                    for (final (i, place) in _saved.indexed)
                      ForecastPage(
                        key: ValueKey(place.id),
                        place: place,
                        repository: widget.repository,
                        location: widget.location,
                        onSearch: _openSearch,
                        active: _page == i + _offset,
                      ),
                  ],
                ),
      bottomNavigationBar: _pageCount <= 1
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: _PageDots(
                  count: _pageCount,
                  current: _page,
                  firstIsLocation: _useLocation,
                ),
              ),
            ),
    );
  }

  /// Lists every page for jumping straight to one, with remove buttons, and
  /// the switch for the "My location" page.
  Widget _buildDrawer() {
    void pick(VoidCallback action) {
      Navigator.of(context).pop();
      action();
    }

    return Drawer(
      child: SafeArea(
        child: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Text('Locations', style: Theme.of(context).textTheme.titleLarge),
            ),
            if (_useLocation)
              ListTile(
                leading: const Icon(Icons.my_location),
                title: const Text('My location'),
                selected: _page == 0,
                onTap: () => pick(() => _goTo(0)),
                trailing: IconButton(
                  tooltip: 'Turn off my location',
                  icon: const Icon(Icons.close),
                  onPressed: () => _setUseLocation(false),
                ),
              ),
            for (final (i, place) in _saved.indexed)
              ListTile(
                leading: const Icon(Icons.place),
                title: Text(place.name),
                subtitle: place.subtitle.isEmpty ? null : Text(place.subtitle),
                selected: _page == i + _offset,
                onTap: () => pick(() => _goTo(i + _offset)),
                trailing: IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.close),
                  onPressed: () => _remove(place),
                ),
              ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.search),
              title: const Text('Add city'),
              onTap: () => pick(_openSearch),
            ),
            if (!_useLocation)
              ListTile(
                leading: const Icon(Icons.my_location),
                title: const Text('Use my location'),
                onTap: () => pick(() => _setUseLocation(true)),
              ),
          ],
        ),
      ),
    );
  }
}

/// Page indicator; the device location page, if shown, gets a small arrow icon.
class _PageDots extends StatelessWidget {
  const _PageDots({required this.count, required this.current, required this.firstIsLocation});
  final int count;
  final int current;
  final bool firstIsLocation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    Color colorAt(int i) => i == current ? scheme.primary : scheme.outlineVariant;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 3),
            child: i == 0 && firstIsLocation
                ? Icon(Icons.near_me, size: 10, color: colorAt(i))
                : Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: colorAt(i)),
                  ),
          ),
      ],
    );
  }
}
