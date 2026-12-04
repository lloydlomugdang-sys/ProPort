import 'package:flutter/material.dart';

import 'motion.dart';

/// A list whose rows move instead of jumping: when the items change
/// (a filter, a search, a delete or an Undo), rows that leave shrink and fade
/// out, new rows open and fade in, and the rows that stay slide to their new
/// places. With reduced motion it just updates.
///
/// Items are matched by [keyOf]. If the kept items change order, the list
/// updates without animating.
class AnimatedRows<T> extends StatefulWidget {
  const AnimatedRows({
    super.key,
    required this.items,
    required this.keyOf,
    required this.itemBuilder,
    this.removedBuilder,
    this.spacing = 10,
    this.padding,
    this.physics,
  });

  final List<T> items;
  final Object Function(T item) keyOf;
  final Widget Function(BuildContext context, T item, int index) itemBuilder;

  /// What a leaving row shows while it closes. Defaults to [itemBuilder].
  /// Return an empty box for rows that already animated away themselves
  /// (a swiped-away row).
  final Widget Function(BuildContext context, T item)? removedBuilder;
  final double spacing;
  final EdgeInsetsGeometry? padding;
  final ScrollPhysics? physics;

  @override
  State<AnimatedRows<T>> createState() => _AnimatedRowsState<T>();
}

class _AnimatedRowsState<T> extends State<AnimatedRows<T>> {
  GlobalKey<AnimatedListState> _listKey = GlobalKey<AnimatedListState>();
  late List<T> _items = List.of(widget.items);

  @override
  void didUpdateWidget(AnimatedRows<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(widget.items);
  }

  void _sync(List<T> next) {
    final list = _listKey.currentState;
    final reduced = Motion.reduced(context);
    final nextKeys = {for (final item in next) widget.keyOf(item)};

    // Kept items must stay in the same order to animate; otherwise reset.
    final kept = [
      for (final item in _items)
        if (nextKeys.contains(widget.keyOf(item))) widget.keyOf(item),
    ];
    final keptKeys = kept.toSet();
    final nextKept = [
      for (final item in next)
        if (keptKeys.contains(widget.keyOf(item))) widget.keyOf(item),
    ];
    var sameOrder = kept.length == nextKept.length;
    for (var i = 0; sameOrder && i < kept.length; i++) {
      sameOrder = kept[i] == nextKept[i];
    }
    if (list == null || reduced || !sameOrder) {
      _items = List.of(next);
      if (!sameOrder) _listKey = GlobalKey<AnimatedListState>();
      return;
    }

    for (var i = _items.length - 1; i >= 0; i--) {
      if (nextKeys.contains(widget.keyOf(_items[i]))) continue;
      final removed = _items.removeAt(i);
      list.removeItem(
        i,
        (context, animation) => _row(
          animation,
          widget.removedBuilder?.call(context, removed) ??
              widget.itemBuilder(context, removed, i),
        ),
        duration: Motion.fast,
      );
    }
    for (var j = 0; j < next.length; j++) {
      if (j < _items.length &&
          widget.keyOf(_items[j]) == widget.keyOf(next[j])) {
        _items[j] = next[j];
        continue;
      }
      _items.insert(j, next[j]);
      list.insertItem(j, duration: Motion.medium);
    }
  }

  Widget _row(Animation<double> animation, Widget child) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Motion.enter,
      reverseCurve: Curves.easeOut,
    );
    return SizeTransition(
      sizeFactor: curved,
      axisAlignment: -1,
      child: FadeTransition(
        opacity: curved,
        child: Padding(
          padding: EdgeInsets.only(bottom: widget.spacing),
          child: child,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedList(
      key: _listKey,
      physics: widget.physics,
      padding: widget.padding,
      initialItemCount: _items.length,
      itemBuilder: (context, index, animation) => _row(
        animation,
        KeyedSubtree(
          key: ValueKey(widget.keyOf(_items[index])),
          child: widget.itemBuilder(context, _items[index], index),
        ),
      ),
    );
  }
}
