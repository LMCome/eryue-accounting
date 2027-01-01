import 'package:material_ui/material_ui.dart';

/// 轻量 Markdown 渲染：支持 ## 标题、- / * 无序列表、1. 有序列表、> 引用、**加粗**。
/// 用于 AI 月报与 AI 对话回答，不引入额外依赖。
class MarkdownLite extends StatelessWidget {
  const MarkdownLite(this.text, {super.key, this.baseStyle, this.selectable = false});
  final String text;
  final TextStyle? baseStyle;
  final bool selectable;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final base = baseStyle ?? theme.textTheme.bodyMedium ?? const TextStyle(fontSize: 14, height: 1.55);
    final lines = text.replaceAll('\r\n', '\n').split('\n');
    final children = <Widget>[];
    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        children.add(const SizedBox(height: 8));
        continue;
      }
      if (line.startsWith('### ')) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 6, bottom: 4),
          child: _rich(context, line.substring(4), base.copyWith(fontSize: 15, fontWeight: FontWeight.w800)),
        ));
      } else if (line.startsWith('## ')) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 5),
          child: _rich(context, line.substring(3), base.copyWith(fontSize: 17, fontWeight: FontWeight.w800)),
        ));
      } else if (line.startsWith('# ')) {
        children.add(Padding(
          padding: const EdgeInsets.only(top: 10, bottom: 5),
          child: _rich(context, line.substring(2), base.copyWith(fontSize: 19, fontWeight: FontWeight.w800)),
        ));
      } else if (line.startsWith('> ')) {
        children.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.only(left: 10),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: scheme.primary, width: 3))),
          child: _rich(context, line.substring(2), base.copyWith(color: scheme.onSurfaceVariant)),
        ));
      } else if (RegExp(r'^[-*•]\s+').hasMatch(line.trim())) {
        final content = line.trim().replaceFirst(RegExp(r'^[-*•]\s+'), '');
        children.add(Padding(
          padding: const EdgeInsets.only(left: 2, top: 2, bottom: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 7, right: 8),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(color: scheme.primary, shape: BoxShape.circle),
                ),
              ),
              Expanded(child: _rich(context, content, base)),
            ],
          ),
        ));
      } else if (RegExp(r'^\d+\.\s+').hasMatch(line.trim())) {
        final match = RegExp(r'^(\d+)\.\s+(.*)$').firstMatch(line.trim())!;
        children.add(Padding(
          padding: const EdgeInsets.only(left: 2, top: 2, bottom: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 24,
                child: Text(
                  '${match.group(1)}.',
                  style: base.copyWith(fontWeight: FontWeight.w700, color: scheme.primary),
                ),
              ),
              Expanded(child: _rich(context, match.group(2)!, base)),
            ],
          ),
        ));
      } else {
        children.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: _rich(context, line.trim(), base),
        ));
      }
    }
    final column = Column(crossAxisAlignment: CrossAxisAlignment.start, children: children);
    return selectable ? SelectableText.rich(TextSpan(children: _inlineSpans(text, base))) : column;
  }

  Widget _rich(BuildContext context, String text, TextStyle style) {
    return Text.rich(TextSpan(children: _inlineSpans(text, style)), style: style);
  }

  List<InlineSpan> _inlineSpans(String text, TextStyle style) {
    final spans = <InlineSpan>[];
    final parts = text.split('**');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].isEmpty) continue;
      spans.add(TextSpan(
        text: parts[i],
        style: i.isOdd ? style.copyWith(fontWeight: FontWeight.w800) : style,
      ));
    }
    return spans;
  }
}
