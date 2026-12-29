import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prism_pop_dashboard/main.dart';
import 'package:prism_pop_dashboard/admin.dart';
import 'package:shared_preferences/shared_preferences.dart';
void main(){ SharedPreferences.setMockInitialValues({}); testWidgets('home golden',(tester) async {
 tester.view.physicalSize=const Size(390,844); tester.view.devicePixelRatio=1;
 final t=DateTime.utc(2026,12,26).toIso8601String();
 GameEvent ev(String type,String app)=>GameEvent({'type':type,'app':app,'deviceId':'d1','appVersion':'1.0.0','clientTime':t});
 final stats=DashboardStats([ev('install','prism_pop'),ev('install','snake_escape')]);
 await tester.pumpWidget(MaterialApp(theme:ThemeData.dark(),home:Scaffold(backgroundColor:const Color(0xFF171038),body:GamesHomeTab(stats:stats))));
 await tester.pump(const Duration(milliseconds:500));
 await expectLater(find.byType(GamesHomeTab),matchesGoldenFile('goldens/home.png'));
});}
