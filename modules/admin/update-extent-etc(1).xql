xquery version "3.1";

declare namespace tei="http://www.tei-c.org/ns/1.0";
declare namespace  cb="http://www.cbeta.org/ns/1.0";

import module namespace config="http://hxwd.org/config" at "/db/apps/tls-app/modules/config.xqm";
import module namespace tlslib="http://hxwd.org/lib" at "/db/apps/tls-app/modules/tlslib.xql";
import module namespace imp="http://hxwd.org/xml-import" at "/db/apps/tls-app/modules/import.xql"; 
import module namespace xed="http://hxwd.org/xml-edit" at "/db/apps/tls-app/modules/xml-edit.xql"; 
import module namespace sgn="http://hxwd.org/signup" at "/db/apps/tls-app/modules/signup.xql"; 
import module namespace tax="http://hxwd.org/taxonomy" at "/db/apps/tls-app/modules/taxonomy.xql";
import module namespace src="http://hxwd.org/search" at "/db/apps/tls-app/modules/search.xql";

(:let $tid := "KR3ea001":)
(:, $t := tlslib:get-doc($tid):)
for $t in collection($config:tls-texts-root)//tei:TEI
 let $x := imp:updateSegCount($t)
 , $y := imp:updateExtent($t)
 , $txtid := $t/@xml:id
 , $catid := tokenize($txtid, "\d{3,4}")[1]
 , $z := if (starts-with($catid, "KR")) then tlslib:checkCat($t, "kr-categories", $catid) else ()
 
return $z