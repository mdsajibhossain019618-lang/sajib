import 'package:flutter_test/flutter_test.dart';
import 'package:neon_brick_breaker/breaker.dart';
void main(){
 test('scaling capped L1-L150',(){
  expect(specForLevel(1).rows,4);
  expect(specForLevel(150).rows,8);
  expect(specForLevel(150).speed,430);
  expect(specForLevel(150).maxHp,4);
  expect(specForLevel(150).seconds,75);
 });
 test('hp within cap',(){for(var l=1;l<=60;l++){final s=specForLevel(l);for(var r=0;r<s.rows;r++){for(var c=0;c<s.cols;c++){expect(brickHp(l,r,c),inInclusiveRange(1,s.maxHp));}}}});
 test('combo and bounce',(){expect(brickScore(9),250);expect(nextCombo(5,true),5);expect(nextCombo(3,false),1);expect(bounceVx(0,300),0);expect(bounceVx(2,300),closeTo(246,.01));});
}
