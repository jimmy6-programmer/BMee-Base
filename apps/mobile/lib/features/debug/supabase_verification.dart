// Verification script to confirm Supabase integration
// Run this to verify the app loads real services from Supabase instead of mock data

import 'package:beloli/shared/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SupabaseVerificationWidget extends ConsumerWidget {
  const SupabaseVerificationWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final servicesAsync = ref.watch(servicesProvider);
    final providerServicesAsync = ref.watch(providerServicesProvider);
    final providersAsync = ref.watch(providersProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Supabase Data Verification'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Verifying Real Supabase Data Integration',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),

            // Services verification
            _buildDataSection(
              'Services',
              servicesAsync,
              (services) => Text('✅ Loaded ${services.length} services from Supabase'),
            ),

            // Provider Services verification
            _buildDataSection(
              'Provider Services',
              providerServicesAsync,
              (providerServices) => Text('✅ Loaded ${providerServices.length} provider-service relationships from Supabase'),
            ),

            // Providers verification
            _buildDataSection(
              'Providers',
              providersAsync,
              (providers) {
                final providerServiceDetails = providers.map((p) =>
                  '${p.name}: ${p.services.length} services (${p.servicesPrices.length} active offerings)'
                ).join('\n');

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('✅ Loaded ${providers.length} providers'),
                    const SizedBox(height: 8),
                    Text(
                      'Provider Details:\n$providerServiceDetails',
                      style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                    ),
                  ],
                );
              },
            ),

            const SizedBox(height: 20),

            // Debug button to test raw service_provider_services query
            ElevatedButton(
              onPressed: () async {
                try {
                  final response = await Supabase.instance.client
                      .from('service_provider_services')
                      .select('*');

                  print('SERVICE_PROVIDER_SERVICES RAW: $response');
                  print('Count: ${response.length}');

                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Raw query returned ${response.length} records. Check console logs.'),
                        duration: const Duration(seconds: 5),
                      ),
                    );
                  }
                } catch (e) {
                  print('Error in raw query: $e');
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Error: $e'),
                        backgroundColor: Colors.red,
                      ),
                    );
                  }
                }
              },
              child: const Text('Test Raw service_provider_services Query'),
            ),

            const SizedBox(height: 10),
            const Text(
              'If you see "Loaded X items" above, the app is successfully fetching real data from Supabase!',
              style: TextStyle(color: Colors.green, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 10),
            const Text(
              'If you see empty lists, you may need to seed the database with services and provider-service relationships.',
              style: TextStyle(color: Colors.orange),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDataSection<T>(
    String title,
    AsyncValue<T> asyncValue,
    Widget Function(T data) dataBuilder,
  ) {
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            asyncValue.when(
              loading: () => const CircularProgressIndicator(),
              error: (error, stack) => Text(
                '❌ Error loading $title: $error',
                style: const TextStyle(color: Colors.red),
              ),
              data: dataBuilder,
            ),
          ],
        ),
      ),
    );
  }
}