xquery version "3.1";
declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls= "http://hxwd.org/ns/1.0";

import module namespace tlslib="http://hxwd.org/lib" at "/db/apps/tls-app/modules/tlslib.xql";
import module namespace config="http://hxwd.org/config" at "/db/apps/tls-app/modules/config.xqm";


declare function local:checkExtent($header as node(), $sum as xs:integer){
    let $extent := <extent xmlns="http://www.tei-c.org/ns/1.0"><measure unit="char" quantity="{$sum}"/><date when-iso="{current-dateTime()}"></date></extent>
    return
    if ($header//tei:fileDesc/tei:extent) then
        update replace $header//tei:fileDesc/tei:extent with $extent
    else 
        if ($header//tei:fileDesc/tei:editionStmt) then
            update insert $extent following $header//tei:fileDesc/tei:editionStmt
        else
            update insert $extent following $header//tei:fileDesc/tei:titleStmt
};



declare function local:clean-string-length($node as node()*){
let $s := $node//text() => string-join('') => normalize-space() => replace(' ', '') => replace('/', '')
return $s => string-length()
};


declare function local:add-internal(){
    (
   for $d in distinct-values(collection($config:tls-data-root)//tei:TEI/@xml:id)
    let $id := substring-before($d, "-ann")
    , $doc := collection($config:tls-texts-root)//tei:TEI[@xml:id=$id]
    return   
        try { tlslib:checkCat($doc, "swl") }
        catch * {$id}
,
   for $d in collection("/db/apps/tls-texts/data/tls")//tei:TEI
    let $id := $d/@xml:id
    , $header := $d/tei:teiHeader
    , $catid := "core"
    where not(starts-with($id, "KR2p"))
   return 
     tlslib:checkCat($header,  $catid)
, 
   for $d in collection($config:tls-translation-root)//tei:TEI
    let $bib := $d/tei:teiHeader//tei:sourceDesc//tei:bibl
    , $textid := substring($bib/@corresp, 2)
    , $lang := $bib/following::tei:lang
    , $catid := "tr-"||data($lang/@xml:lang)
    , $doc := collection($config:tls-texts-root)//tei:TEI[@xml:id=$textid]
    return   
        try { tlslib:checkCat($doc, $catid) }
        catch * {<err n="{data($d/@xml:id)}" catid="{$catid}" tx="{$textid}" d="{$doc/@xml:id}">{$bib}</err>}
    )
};

declare function local:runupdates(){
(

for $d in collection("/db/apps/tls-texts/data")//tei:TEI
  let $id := $d/@xml:id
  , $header := $d/tei:teiHeader
  , $catid := substring($id, 1, 4)
  where starts-with($catid, "KR")
return 
  tlslib:checkCat($header,  $catid)
,
for $d in collection("/db/apps/tls-texts/data/tls")//tei:TEI
  let $id := $d/@xml:id
  , $header := $d/tei:teiHeader
  , $catid := "core"
  where not(starts-with($id, "KR2p"))
return 
  tlslib:checkCat($header,  $catid)

,
for $d in doc("/db/apps/tls-texts/meta/textdates.xml")//data
let $kid := substring($d/@corresp, 2)
, $datcat := data($d/@tls-dates)
, $teid := collection("/db/apps/tls-texts/data")//tei:TEI[@xml:id=$kid]/tei:teiHeader
where string-length($datcat) > 0
return
    if ($teid) then tlslib:checkCat($teid, $datcat) else ()

,

for $d in collection("/db/apps/tls-texts/data/chant/CH2")//tei:TEI
  let $id := $d/@xml:id
  , $teid := $d/tei:teiHeader
  , $catid := "dat04500"
return 
    if ($teid) then tlslib:checkCat($teid, $catid) else ()
,

for $d in collection("/db/apps/tls-texts/data/chant/CH1")//tei:TEI
  let $id := $d/@xml:id
  , $teid := $d/tei:teiHeader
  , $catid := "dat05000"
return 
    if ($teid) then tlslib:checkCat($teid, $catid) else ()

, 
for $d in doc("/db/apps/tls-texts/meta/chant-tax.xml")//category
let $kid := data($d/@krid)
, $cid := data($d/@xml:id)
, $teid := collection("/db/apps/tls-texts/data")//tei:TEI[@xml:id=$cid]/tei:teiHeader
, $datcat := substring($kid, 1, 4)
return
(:    $teid:)
    if ($teid) then tlslib:checkCat($teid,  $datcat) else ()
)
};

(:  
for $d in collection("/db/apps/tls-texts/data")//tei:TEI
  let $header := $d/tei:teiHeader
  , $body := $d/tei:text/tei:body
  , $sum := sum(for $s in $body//tei:seg return local:clean-string-length($s))
return 
  local:checkExtent($header, $sum)
:)

local:add-internal()