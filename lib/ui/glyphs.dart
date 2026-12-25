part of '../application.dart';

const gold = Color(0xffc8a45d);
const homeIcon = Glyph([
  GlyphPath('M3 10L12 3L21 10V19Q21 21 19 21H15V14H9V21H5Q3 21 3 19Z'),
]);
const caseIcon = Glyph([
  GlyphBox(2, 7, 22, 21, 3),
  GlyphPath(
    'M8 7V5Q8 3 10 3H14Q16 3 16 5V7M2 12H22M12 11V14',
    role: GlyphRole.line,
  ),
]);
const aiIcon = Glyph([
  GlyphPath('M10 3Q11 12 19 13Q11 14 10 22Q9 14 2 13Q9 12 10 3Z'),
  GlyphPath('M19 2V8M16 5H22', role: GlyphRole.line),
]);
const lawIcon = Glyph([
  GlyphPath('M12 5Q7 2 2 4V19Q7 17 12 20Q17 17 22 19V4Q17 2 12 5ZM12 5V20'),
]);
const personIcon = Glyph([
  GlyphCircle(12, 7, 4),
  GlyphPath('M4 21Q4 14 12 14Q20 14 20 21Z'),
]);
const menuIcon = Glyph([
  GlyphBox(2, 4, 22, 20, 4, role: GlyphRole.line),
  GlyphPath('M9 4V20M5 9H6M5 12H6', role: GlyphRole.line),
]);
const calendarIcon = Glyph([
  GlyphBox(3, 5, 21, 21, 3),
  GlyphPath('M3 10H21M8 3V7M16 3V7M8 15H11', role: GlyphRole.line),
]);
const cashIcon = Glyph([
  GlyphCircle(12, 12, 10),
  GlyphPath('M8 7L12 11L16 7M8 11H16M8 14H16M12 11V18', role: GlyphRole.line),
]);
const mailIcon = Glyph([
  GlyphBox(2, 5, 22, 19, 3),
  GlyphPath('M3 7L12 13L21 7', role: GlyphRole.line),
]);
const plusIcon = Glyph([GlyphPath('M4 12H20M12 4V20', role: GlyphRole.line)]);
const refreshIcon = Glyph([
  GlyphPath('M20 10A8 8 0 1 0 20 15M15 10H20V5', role: GlyphRole.line),
]);
const settingsIcon = Glyph([
  GlyphPath('M3 7H9M15 7H21M3 17H5M11 17H21', role: GlyphRole.line),
  GlyphCircle(12, 7, 3),
  GlyphCircle(8, 17, 3),
]);
const scales = Glyph([
  GlyphPath(
    'M12 3V21M6 21H18M3 7L21 5M5 7L1 15H9L5 7M19 6L15 14H23L19 6M1 15Q5 20 9 15M15 14Q19 19 23 14',
    role: GlyphRole.line,
  ),
]);
const mainTabs = ['首页', '案件', 'AI', '法规', '我的'];
const icons = [homeIcon, caseIcon, aiIcon, lawIcon, personIcon];
const caseTabs = ['案件管理', '客户管理', '日程待办', '文书模板', '财务管理'];
const caseIcons = [caseIcon, personIcon, calendarIcon, lawIcon, cashIcon];

class BrandMark extends StatelessWidget {
  const BrandMark(this.size, {super.key});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRSuperellipse(
    borderRadius: BorderRadius.circular(size * .22),
    child: Image.asset(
      'assets/images/juriona.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
      filterQuality: FilterQuality.high,
    ),
  );
}
