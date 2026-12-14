import 'dart:async';

import 'package:finova_ai/data/models.dart';
import 'package:finova_ai/data/repositories.dart';
import 'package:finova_ai/design/tokens.dart';
import 'package:finova_ai/design/widgets/common.dart';
import 'package:finova_ai/router/app_router.dart';
import 'package:finova_ai/state/providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

enum _Range {
  all('Todo', null),
  today('Hoy', 0),
  week('7 días', 6),
  month('30 días', 29);

  new(this.label, this.daysBack);

  final String label;
  final int? daysBack;

  DateTime? get from {
    if (daysBack == null) return null;
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day - daysBack!);
  }
}

/// Historial de cobros con filtros por estado y fecha, búsqueda y paginación.
class HistoryPage extends ConsumerStatefulWidget {
  const new({super.key});

  @override
  ConsumerState<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends ConsumerState<HistoryPage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;

  ChargeStatus? _status;
  _Range _range = _Range.all;
  final List<Charge> _items = [];
  DateTime? _nextBefore;
  bool _loading = false;
  bool _searchOpen = false;
  Object? _error;
  int _request = 0;

  ChargeFilter get _filter =>
      ChargeFilter(status: _status, from: _range.from, search: _search.text);

  @override
  void initState() {
    super.initState();
    unawaited(_load(reset: true));
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 300) {
        unawaited(_load());
      }
    });
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false}) async {
    if (!reset && (_loading || _nextBefore == null)) return;
    final id = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final repo = ref.read(chargesRepositoryProvider);
      final page = await repo.list(
        filter: _filter,
        before: reset ? null : _nextBefore,
      );
      if (!mounted || id != _request) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page.items);
        _nextBefore = page.nextBefore;
      });
      // Los pendientes ya vencidos solo cambian de estado al pedir su detalle.
      final settled = await repo.settle(page.items, onlyOverdue: true);
      if (!mounted || id != _request) return;
      setState(() {
        for (final c in settled) {
          final i = _items.indexWhere((old) => old.id == c.id);
          if (i >= 0) _items[i] = c;
        }
      });
    } on Exception catch (e) {
      if (!mounted || id != _request) return;
      setState(() {
        _error = e;
        // La lista anterior es de otro filtro: dejarla sería mostrar datos
        // que no corresponden.
        if (reset) _items.clear();
      });
    } finally {
      if (mounted && id == _request) setState(() => _loading = false);
    }
  }

  void _toggleSearch() {
    _debounce?.cancel();
    final hadSearch = _search.text.isNotEmpty;
    setState(() {
      _searchOpen = !_searchOpen;
      if (!_searchOpen) _search.clear();
    });
    // Cerrar la búsqueda la quita: un filtro que no se ve confunde.
    if (!_searchOpen && hadSearch) unawaited(_load(reset: true));
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 350),
      () => _load(reset: true),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.finova;
    ref.listen(salesRevisionProvider, (_, _) => _load(reset: true));
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () => _load(reset: true),
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  Space.page,
                  Space.md,
                  Space.page,
                  0,
                ),
                sliver: SliverList.list(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Actividad',
                            style: context.text.headlineMedium,
                          ),
                        ),
                        IconButton(
                          tooltip: _searchOpen ? 'Cerrar búsqueda' : 'Buscar',
                          style: IconButton.styleFrom(backgroundColor: c.card),
                          onPressed: _toggleSearch,
                          icon: Icon(
                            _searchOpen
                                ? Icons.close_rounded
                                : Icons.search_rounded,
                          ),
                        ),
                      ],
                    ),
                    AnimatedSize(
                      duration: Motion.base,
                      child: _searchOpen
                          ? Padding(
                              padding: const EdgeInsets.only(top: Space.md),
                              child: TextField(
                                controller: _search,
                                autofocus: true,
                                onChanged: _onSearch,
                                decoration: InputDecoration(
                                  hintText: 'Concepto, monto, referencia o ID',
                                  prefixIcon: const Icon(Icons.search_rounded),
                                  suffixIcon: _search.text.isEmpty
                                      ? null
                                      : IconButton(
                                          tooltip: 'Limpiar',
                                          icon: const Icon(Icons.clear_rounded),
                                          onPressed: () {
                                            _search.clear();
                                            unawaited(_load(reset: true));
                                          },
                                        ),
                                ),
                              ),
                            )
                          : const SizedBox(width: double.infinity),
                    ),
                    const SizedBox(height: Space.md),
                    _ChipsRow(
                      children: [
                        for (final r in _Range.values)
                          ChoiceChip(
                            label: Text(r.label),
                            selected: _range == r,
                            onSelected: (_) {
                              setState(() => _range = r);
                              unawaited(_load(reset: true));
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.sm),
                    _ChipsRow(
                      children: [
                        ChoiceChip(
                          label: const Text('Todos'),
                          selected: _status == null,
                          onSelected: (_) {
                            setState(() => _status = null);
                            unawaited(_load(reset: true));
                          },
                        ),
                        for (final s in ChargeStatus.values)
                          ChoiceChip(
                            label: Text(s.label),
                            selected: _status == s,
                            onSelected: (_) {
                              setState(() => _status = s);
                              unawaited(_load(reset: true));
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: Space.md),
                  ],
                ),
              ),
              _results(),
              const SliverToBoxAdapter(child: SizedBox(height: Space.xxxl)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _results() {
    if (_error != null && _items.isEmpty) {
      return SliverToBoxAdapter(
        child: ErrorView(error: _error!, onRetry: () => _load(reset: true)),
      );
    }
    if (_items.isEmpty) {
      return SliverToBoxAdapter(
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(Space.xxxl),
                child: Center(child: CircularProgressIndicator()),
              )
            : const EmptyState(
                icon: Icons.receipt_long_rounded,
                title: 'Sin movimientos',
                message: 'No hay cobros con estos filtros.',
              ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: Space.page),
      sliver: SliverList.builder(
        itemCount: _items.length + 1,
        itemBuilder: (context, i) {
          if (i == _items.length) {
            if (_error != null) {
              return NoticeBox(
                errorMessage(_error!),
                danger: true,
                actionLabel: 'Reintentar',
                onAction: _load,
              );
            }
            return _loading
                ? const Padding(
                    padding: EdgeInsets.all(Space.lg),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : const SizedBox.shrink();
          }
          final ch = _items[i];
          return ChargeTile(
            charge: ch,
            onTap: () => context.push(Routes.chargeDetail(ch.id)),
          );
        },
      ),
    );
  }
}

class _ChipsRow extends StatelessWidget {
  const new({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (i, w) in children.indexed) ...[
            if (i > 0) const SizedBox(width: Space.sm),
            w,
          ],
        ],
      ),
    );
  }
}
