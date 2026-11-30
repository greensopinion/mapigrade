import 'package:flutter/material.dart';

/// The card at the top left of a showcase screen: a header with a back
/// control when the route can be popped, [title] and [actions], then
/// [children], scrolling when they don't fit. When [collapsible], a control
/// at the top right hides [children], leaving the header.
class DemoPanel extends StatefulWidget {
  const DemoPanel({
    super.key,
    required this.title,
    this.actions = const [],
    this.collapsible = false,
    required this.children,
  });

  final String title;
  final List<Widget> actions;
  final bool collapsible;
  final List<Widget> children;

  @override
  State<DemoPanel> createState() => _DemoPanelState();
}

class _DemoPanelState extends State<DemoPanel> {
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Positioned(
      top: 0,
      left: 0,
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 300,
              maxHeight: MediaQuery.sizeOf(context).height - 96,
            ),
            child: Card(
              color: theme.colorScheme.surface.withValues(alpha: 0.92),
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(12, 4, 4, _collapsed ? 4 : 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        if (ModalRoute.of(context)?.canPop ?? false)
                          const BackButton(),
                        Expanded(
                          child: Text(
                            widget.title,
                            style: theme.textTheme.titleSmall,
                          ),
                        ),
                        if (!_collapsed) ...widget.actions,
                        if (widget.collapsible)
                          IconButton(
                            tooltip: _collapsed ? 'Expand' : 'Collapse',
                            icon: Icon(
                              _collapsed
                                  ? Icons.expand_more
                                  : Icons.expand_less,
                            ),
                            onPressed: () =>
                                setState(() => _collapsed = !_collapsed),
                          ),
                      ],
                    ),
                    if (!_collapsed) ...widget.children,
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
