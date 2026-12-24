import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../widgets/common.dart';
import 'restaurant_screen.dart';

/// Searches restaurants by name and cuisine, and dishes across all menus.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Future<_Catalog>? _catalog;
  String _query = '';

  Future<_Catalog> _loadCatalog() async {
    final api = AppScope.read(context).api;
    final restaurants = await api.restaurants();
    final menus = await Future.wait(restaurants.map((r) => api.menu(r.id)));
    return _Catalog(restaurants, {
      for (var i = 0; i < restaurants.length; i++) restaurants[i].id: menus[i],
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                hintText: 'Restaurants and dishes',
                prefixIcon: const Icon(Icons.search),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () {
                          _controller.clear();
                          setState(() => _query = '');
                        },
                      ),
              ),
              onChanged: (value) => setState(() {
                _query = value.trim().toLowerCase();
                if (_query.isNotEmpty) _catalog ??= _loadCatalog();
              }),
            ),
          ),
          Expanded(child: _results()),
        ],
      ),
    );
  }

  Widget _results() {
    if (_query.isEmpty) {
      return const Center(child: Text('Try "biryani", "momos" or "cake"'));
    }
    return FutureBuilder<_Catalog>(
      future: _catalog,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return ErrorRetry(
            message: "Search isn't available right now.",
            onRetry: () => setState(() => _catalog = _loadCatalog()),
          );
        }
        final catalog = snapshot.data;
        if (catalog == null) {
          return const Center(child: CircularProgressIndicator());
        }

        final restaurants = catalog.restaurants
            .where(
              (r) =>
                  r.name.toLowerCase().contains(_query) ||
                  r.cuisines.any((c) => c.toLowerCase().contains(_query)),
            )
            .toList();
        final dishes = [
          for (final r in catalog.restaurants)
            for (final item in catalog.menus[r.id]!)
              if (item.name.toLowerCase().contains(_query))
                (restaurant: r, item: item),
        ];
        if (restaurants.isEmpty && dishes.isEmpty) {
          return Center(child: Text('Nothing found for "$_query"'));
        }
        return ListView(
          children: [
            if (restaurants.isNotEmpty) const _Heading('Restaurants'),
            for (final r in restaurants)
              ListTile(
                leading: CircleAvatar(
                  backgroundColor: Color(r.accent),
                  child: Text(
                    r.name[0],
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                title: Text(r.name),
                subtitle: Text(
                  '${r.cuisines.join(', ')} · ${r.etaMinutes} min',
                ),
                trailing: RatingBadge(rating: r.rating),
                onTap: () => openRestaurant(context, r),
              ),
            if (dishes.isNotEmpty) const _Heading('Dishes'),
            for (final d in dishes)
              ListTile(
                leading: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: VegMarker(veg: d.item.veg),
                ),
                title: Text(d.item.name),
                subtitle: Text(
                  '${d.restaurant.name} · ${formatRupees(d.item.price)}',
                ),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openRestaurant(context, d.restaurant),
              ),
            const SizedBox(height: 24),
          ],
        );
      },
    );
  }
}

class _Catalog {
  _Catalog(this.restaurants, this.menus);

  final List<Restaurant> restaurants;
  final Map<String, List<MenuItem>> menus;
}

class _Heading extends StatelessWidget {
  const _Heading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w800),
    ),
  );
}
