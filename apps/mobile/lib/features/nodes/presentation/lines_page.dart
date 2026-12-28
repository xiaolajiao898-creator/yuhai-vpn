import 'package:go_router/go_router.dart';

import '../../../app/routes.dart';
import '../../../ui/ui.dart';
import 'line_browser.dart';

class LinesPage extends StatelessWidget {
  const LinesPage({super.key});

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return YhCanvas(
      child: Padding(
        padding: EdgeInsets.only(left: pad.left, right: pad.right),
        child: LineBrowser(onChosen: () => context.go(Routes.home)),
      ),
    );
  }
}
