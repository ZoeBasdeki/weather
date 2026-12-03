import 'package:flutter/material.dart';

/// Shown when there is nothing to forecast yet: no saved cities and no
/// "My location" page. City search comes first; location is only asked for
/// after the user taps "Use my location".
class WelcomeView extends StatelessWidget {
  const WelcomeView({super.key, required this.onSearch, required this.onUseLocation});

  final VoidCallback onSearch;
  final VoidCallback onUseLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.wb_sunny_outlined, size: 64, color: theme.colorScheme.primary),
              const SizedBox(height: 16),
              Text(
                'Welcome to Weather Z',
                style: theme.textTheme.headlineSmall,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Where would you like to see the weather?',
                style: theme.textTheme.bodyLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: onSearch,
                icon: const Icon(Icons.search),
                label: const Text('Search for a city'),
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: onUseLocation,
                icon: const Icon(Icons.my_location),
                label: const Text('Use my location'),
              ),
              const SizedBox(height: 16),
              Text(
                'Your location is approximate (about town-sized) and is only used to '
                'get the weather. You can turn it off any time in the menu.',
                style: theme.textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
