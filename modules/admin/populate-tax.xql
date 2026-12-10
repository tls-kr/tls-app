xquery version "3.1";
declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls= "http://hxwd.org/ns/1.0";

import module namespace tlslib="http://hxwd.org/lib" at "/db/apps/tls-app/modules/tlslib.xql";
import module namespace config="http://hxwd.org/config" at "/db/apps/tls-app/modules/config.xqm";
import module namespace src="http://hxwd.org/search" at "/db/apps/tls-app/modules/search.xql";
import module namespace bib="http://hxwd.org/biblio" at "/db/apps/tls-app/modules/biblio.xql";

declare variable $local:cat := "kr-categories";
(:declare variable $local:cat := "tls-dates"; :)
declare variable $local:tax := (doc($config:tls-texts-meta||"/taxonomy.xml")//tei:category[@xml:id=$local:cat]//tei:category |  doc($config:tls-texts-meta||"/taxonomy.xml")//tei:category[@xml:id=$local:cat] );

declare function local:update-tax($t, $type, $val){
    switch($type)
    case "docs" return if ($t/@docs) then update replace $t/@docs with $val else update insert attribute {$type} {$val} into $t
    case "chars" return if ($t/@chars) then update replace $t/@chars with $val else update insert attribute {$type} {$val} into $t
    case "segs" return if ($t/@segs) then update replace $t/@segs with $val else update insert attribute {$type} {$val} into $t
    case "docs-sum" return
        let $sum := sum(for $c in $t//tei:category/@docs return xs:int($c)) + ( if ($t/@docs) then xs:int($t/@docs) else 0)
        return
        if ($t/@docs-sum) then 
        update replace $t/@docs-sum with $sum else update insert attribute {$type} {$sum} into $t
    case "chars-sum" return 
        let $sum := sum(for $c in $t//tei:category/@chars return xs:int($c)) + (if ($t/@chars) then xs:int($t/@chars) else 0)
        return
        if ($t/@chars-sum) then 
        update replace $t/@chars-sum with $sum else update insert attribute {$type} {$sum} into $t
    case "segs-sum" return 
        let $sum := sum(for $c in $t//tei:category/@segs return xs:int($c)) + ( if ($t/@segs) then xs:int($t/@segs) else 0)
        return
        if ($t/@segs-sum) then 
        update replace $t/@segs-sum with $sum else update insert attribute {$type} {$sum} into $t
    default return ()
};

declare function local:delete-atts(){
   for $t in $local:tax
    for $a in ($t/@* except ($t/@xml:id, $t/@ana))
    return update delete $a
    };

declare function local:first-run(){
for $t in $local:tax
let $tid := $t/@xml:id
let $d := collection($config:tls-texts-root)//tei:catRef[@target="#"||$tid]
, $docs := count($d)
, $chars := sum(for $c in $d/ancestor::tei:TEI//tei:measure[@unit="char"]/@quantity return xs:int($c))
, $segs := sum(for $c in $d/ancestor::tei:TEI//tei:measure[@unit="seg"]/@quantity return xs:int($c))
, $prep := (update delete $t/@n, update delete $t/@ratio)
return
    (local:update-tax($t, "docs", $docs),
    local:update-tax($t, "chars", $chars),
    local:update-tax($t, "segs", $segs))
};

declare function local:second-run(){
for $t in $local:tax
let $tid := $t/@xml:id
return
if ($t//tei:category) then 
    for $type in ("chars-sum", "docs-sum", "segs-sum")
    return local:update-tax($t, $type, "0")

else ()

};

declare function local:add-ratio(){
(:let $tax := ( doc($config:tls-texts-meta||"/taxonomy.xml")//tei:category[@xml:id="kr-categories"]//tei:category |  doc($config:tls-texts-meta||"/taxonomy.xml")//tei:category[@xml:id="kr-categories"] ):)
for $t in $local:tax
let $tid := $t/@xml:id
, $p := $t/parent::tei:category
, $cn := $p/tei:category
for $type in ("chars", "docs", "segs")
    return
    switch ($type)
    case "chars" return 
        let $cs := sum(for $c in $cn return if ($c/@chars-sum) then xs:int($c/@chars-sum) else xs:int($c/@chars))
        , $r := (if ($t/@chars-sum) then $t/@chars-sum else $t/@chars) div $cs
        return
        if ($t/@chars-ratio) then 
         update replace $t/@chars-ratio with $r else update insert attribute {"chars-ratio"} {$r} into $t
    case "segs" return 
        let $cs := sum(for $c in $cn return if ($c/@segs-sum) then xs:int($c/@segs-sum) else xs:int($c/@segs))
        , $r := (if ($t/@segs-sum) then $t/@segs-sum else $t/@segs) div $cs
        return
        if ($t/@segs-ratio) then 
         update replace $t/@segs-ratio with $r else update insert attribute {"segs-ratio"} {$r} into $t
    default return ()

};


(
local:delete-atts()
,local:first-run(),
local:second-run(),
local:add-ratio()
)
