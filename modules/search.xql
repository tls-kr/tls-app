xquery version "3.1";
(:~
: This module provides the search functions used by the web version
: of the TLS. 
: 2022-11-16
: @author Christian Wittern  cwittern@yahoo.com
: @version 1.0
:)

module namespace src="http://hxwd.org/search";

import module namespace cat="http://hxwd.org/lib/text-catalog" at "lib/text-catalog.xqm";

import module namespace templates="http://exist-db.org/xquery/templates" ;
import module namespace config="http://hxwd.org/config" at "config.xqm";
(:import module namespace krx="http://hxwd.org/krx-utils" at "krx-utils.xql";:)
import module namespace wd="http://hxwd.org/wikidata" at "wikidata.xql"; 
import module namespace bib="http://hxwd.org/biblio" at "biblio.xql";
import module namespace tlslib="http://hxwd.org/lib" at "tlslib.xql";
import module namespace log="http://hxwd.org/log" at "log.xql";
import module namespace tu="http://hxwd.org/utils" at "tlsutils.xql";
import module namespace dbu="http://exist-db.org/xquery/utility/db" at "db-utility.xqm";

import module namespace lu="http://hxwd.org/lib/utils" at "lib/utils.xqm";
import module namespace lmd="http://hxwd.org/lib/metadata" at "lib/metadata.xqm";
import module namespace lus="http://hxwd.org/lib/user-settings" at "lib/user-settings.xqm";
import module namespace lgrp="http://hxwd.org/lib/group-by" at "lib/group-by.xqm";
import module namespace lrh="http://hxwd.org/lib/render-html" at "lib/render-html.xqm";
import module namespace lpm="http://hxwd.org/lib/permissions" at "lib/permissions.xqm";
import module namespace lsf="http://hxwd.org/lib/syn-func" at "lib/syn-func.xqm";
import module namespace ltr="http://hxwd.org/lib/translation" at "lib/translation.xqm";

import module namespace roaster="http://e-editiones.org/roaster";


declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";

declare namespace mf="http://kanripo.org/ns/KRX/Manifest/1.0";
declare namespace tx="http://exist-db.org/tls";

declare variable $src:log := $config:tls-log-collection || "/app";

declare variable $src:SESSION := "tls:results";

declare variable $src:search-texts := "1";
declare variable $src:search-dic   := "2";
declare variable $src:search-trans := "3";
declare variable $src:search-field := "4";
declare variable $src:search-one-text := "5";
declare variable $src:search-tr-lines := "6";
declare variable $src:search-titles := "7";
declare variable $src:search-tabulated := "8";
declare variable $src:search-advanced := "9";
declare variable $src:search-bib := "10";
declare variable $src:search-notes := "11";
declare variable $src:textlist := "12";
declare variable $src:ngtype := ($src:search-texts,$src:search-one-text,$src:search-tr-lines,$src:search-tabulated);                           
declare variable $src:sortmax := 5000;
declare variable $src:cutoff := (0.2, 0.3, 0.5);
declare variable $src:rtype := map{"None" : "None", "chars" : "Matches / Total Characters (MF/ICF)", "segs" : "Matches / Segments (MF/ISF)" };

declare function src:itemcount($request as map(*)){
};
(: 2026-06-30: removed onclick="krx_items('1')", replaced with href :)
declare function src:itemcount-disabled($request as map(*)){
    try {
        let $s-time := util:system-dateTime()
        let $query as xs:string := $request?parameters?query
        , $mode as xs:string := $request?parameters?mode
        , $search-type as xs:string := $request?parameters?search-type
        , $textid as xs:string := $request?parameters?textid
        , $filter as xs:string := $request?parameters?filter
        , $cat := map{}
        , $hits := src:ngram-query($query, $mode, $search-type, $textid, $cat)
        return
        <span>{" 漢リポ: ",
     <a class="btn badge badge-light chn-font" target="kanripo" title="Search {$query} in Kanseki Repository" style="background-color:paleturquoise" href="https://www.kanripo.org/search?query={$query}" target='kanripo'>{$query}:<span id="krxitemcount">{count($hits?all-hits)}</span></a>
     }</span>
    }
    catch * {
        roaster:response(400, map { "error": $err:description })        
    }
};
declare function src:items($request as map(*)){
    try {
        let $s-time := util:system-dateTime()
        let $query as xs:string := $request?parameters?query
        , $start as xs:int := xs:int($request?parameters?start)
        , $limit as xs:int := xs:int($request?parameters?limit)
        , $mode as xs:string := $request?parameters?mode
        , $search-type as xs:string := $request?parameters?search-type
        , $textid as xs:string := $request?parameters?textid
        , $filter as xs:string := $request?parameters?filter
        , $cat := map{}
        , $hits := src:ngram-query($query, $mode, $search-type, $textid, $cat)
        , $map :=     
        map{"hits" : if ($search-type = $src:ngtype) then $hits?hits else $hits, 
        "totalhits": if ($search-type = $src:ngtype) then $hits?all-hits else (), 
       "query" : $query, 
       "mode" : $mode, 
       "start" : $start,
       "search-type" : $search-type, 
       "textid" : $textid, 
       "resno" : $limit, 
       "cat" : $cat, 
       "s-time": $s-time}

        , $show := src:show-item-results($map)
        return
            roaster:response(200, 
            $show)
    }
    catch * {
        roaster:response(400, map { "error": $err:description })        
    }
};

declare function src:show-item-results($map as map(*)){
    let $q1 := substring($map?query, 1, 1)
    return
    <div>
    <table class="table">
    {  try{
    for $hx at $c0 in subsequence($map?hits, $map?start, $map?resno)
      for $h at $c in try { util:expand($hx)//exist:match/ancestor::tei:seg } catch * {"x"}
      let $loc :=  $h/@xml:id
      , $m1 := try { substring(($h/exist:match)[1]/text(), 1, 1) } catch * {"x"}
      , $cseg := collection($config:tls-texts-root)//tei:seg[@xml:id=$loc]
      , $head :=  lmd:get-metadata($cseg, "head")
      , $title := lmd:get-metadata($cseg, "title")
      , $textid := lmd:get-metadata($cseg, "textid")
      where  $m1 = $q1
    return
      <tr>
        <td class="chn-font">{$c0 + $map?start -1}({$c})</td>
        <td><a href="textview.html?location={$loc}&amp;query={$map?query}">{$title, " / ", $head}</a>
        <span class="btn badge badge-light " onclick="show_dialog('text-info', {{'textid': '{lmd:get-metadata($cseg, 'textid')}'}})" title="Information about this text">
           <img class="icon "  src="resources/icons/octicons/svg/info.svg"/></span>
        </td>
        <td class="chn-font">{ try { 
        for $sh in $h/preceding-sibling::tei:seg[position()<4] return lrh:proc-seg($sh,map{"punc" : true(), "lpb" : false()}),
        lrh:proc-seg($h, map{"punc" : true(), "lpb" : false()}),
        for $sh in $h/following-sibling::tei:seg[position()<4] return lrh:proc-seg($sh, map{"punc" : true(), "lpb" : false()})} catch * {()}}
        </td>
        </tr>
        } catch * {$err:description}
    }
    </table>
    <nav aria-label="Page navigation">
      <ul class="pagination">
        <li class="page-item"><a class="page-link {if (xs:int($map?start) = 1) then "disabled" else ()}" href="#" onclick="krx_items('{xs:int($map?start) - xs:int($map?resno)}')">&#171;</a></li>
        <li class="page-item"><a class="page-link" href="#" onclick="krx_items('{xs:int($map?start) + xs:int($map?resno)}')">&#187;</a></li>
      </ul>
     </nav>
    </div>

};


declare function src:textlist-allowed() as xs:boolean {
    sm:is-authenticated() and sm:id()//sm:real/sm:username/text() ne "guest"
};

(: search related functions :)
(:~
: This is called from search.html
: @param  $query  This is the querystring from the search dialog
: @param  $search-type The type of search: 1=text, 2=dictionary 3=translation
:)
declare 
    %templates:wrap
function src:query($node as node()*, $model as map(*), $query as xs:string?, $mode as xs:string?, $search-type as xs:string?, $textid as xs:string?, $filter as xs:string?)
{
    session:create(),
    let $s-time := util:system-dateTime()
    let $cat := map:merge(for $c in tokenize($filter, ";") 
                           return
                            if (string-length($c) > 0) then
                             let $ck := tokenize($c, ":")
                             return map:entry($ck[1], $ck[2])
                           else () )
    let $deny-textlist := $search-type = $src:textlist and not(src:textlist-allowed())
    let $hits := 
     if ($deny-textlist) then ()
     else
     switch($search-type)
     case $src:search-texts 
     case $src:search-one-text
     case $src:search-tr-lines
     case $src:search-tabulated return 
        src:ngram-query($query, $mode, $search-type, $textid, $cat) 
     case $src:search-dic return
      (: searching for kanji in dictionary, eg. the words in concepts :)
       src:dic-query($query, $mode)
     case $src:search-trans return
      (: searching for word in translations :)
       src:tr-query($query, $mode, $textid)
     case $src:search-titles return
      (: searching for word in titles :)
       src:title-query($query, $mode)
     case $src:search-field return
       src:do-query($query, $mode)
     case $src:search-advanced return
       src:advanced-search($query, $mode)
     case $src:search-bib return
       bib:biblio-search($query, $mode, $textid)
     case $src:textlist return
       src:textlist($cat)
     default return "Unknown search type"
    let $store := session:set-attribute($src:SESSION, $hits)
    , $totalhits := 0 (: if ($search-type = ($src:search-texts, $src:search-one-text ,$src:search-tr-lines, $src:search-tabulated)) then  
        session:get-attribute($src:SESSION || ".totalhits") 
        else count($hits) :)

    return
    
    map{"hits" : if ($search-type = $src:ngtype) then $hits?hits else $hits, "totalhits": if ($search-type = $src:ngtype) then $hits?all-hits else (), "query" : $query, "mode" : $mode, "search-type" : $search-type, "textid" : $textid, "resno" : 50, "cat" : $cat, "s-time": $s-time}
};

declare function src:shortcut-results($node as node(), $model as map(*)) as element()? {
    let $shortcut := request:get-attribute("hxwd.search.shortcut")
    let $matches := $shortcut?matches?*
    where exists($matches)
    return
        <div class="alert alert-info">
            <p>{
                if (count($matches) gt 1) then "Choose a text or passage for this shortcut."
                else "Passage " || $shortcut?ref || " was not found. You can open the text below."
            }</p>
            <ul>{
                for $match in $matches
                return <li>
                    <a href="{cat:reader-link(($match?location, $match?id)[1])}">{
                        $match?title || " (" || $match?id || ")" ||
                        (if ($match?passage) then " — " || $match?passage else "")
                    }</a>
                </li>
            }</ul>
        </div>
};

declare function src:do-query($queryStr as xs:string?, $mode as xs:string?)
{
    let $dataroot := ($config:tls-data-root, $config:tls-texts-root, $config:tls-user-root, $config:tls-translation-root),
    $query := src:create-query(lower-case($queryStr), $mode),
    $hits := for $h in collection($dataroot)//tei:div[ft:query(., $query)]
            where $h/@type != "swl" return $h,
    $types := map:merge(for $hit in $hits
        let $type := if ($hit/@type) then data($hit/@type) else "none"
        group by $type
        return map:entry($type, $hit)),
    $store := session:set-attribute($src:SESSION || ".types", $types)
    for $hit in $hits
    order by ft:score($hit) descending
    return $hit
};



declare
    %templates:wrap
function src:from-session($node as node()*, $model as map(*)) {
    map:entry("hits", session:get-attribute($src:SESSION))
};

declare %templates:default("start", 1)
function src:show-hits-short($node as node()*, $model as map(*),$start as xs:int)
{   <div>
    {for $hit at $p in subsequence($model("hits"), $start, 10)
    let $kwic := src:get-kwic($hit, <config width="40"/>, <a></a>)
    return
    <div class="tls-concept" xmlns="http://www.w3.org/1999/xhtml">
      <h3>{$hit/ancestor::tei:head/text()}</h3>
      <span class="number">{$start + $p - 1}</span>
      <span>{data($hit/@type)}</span>
      { $kwic }
    </div>
    }</div>
};    



declare %private function src:filter($node as node(), $mode as xs:string?) as text()?
{
    if ($mode eq 'before') then 
    text {concat($node, ' ') }
    else 
    text {concat(' ', $node) }
};

(: temporarily added the search code here to see if the search is working at all
 this should just be count($model("hits"))
:)
declare
    %templates:wrap
function src:hit-count($node as node()*, $model as map(*), $query as xs:string?) {
   $model?totalhits
};
(: $sset/tls:item[@type='search-ratio']/@value :)
(: section is the search section of the settings file :)
declare %private function src:src-options($section as node()){
<p><b title="This algorithm is used to evaluate the matches in every category against the expected matches.">Select algorithm for display</b>
<select class="form-control chn-font" id="search-ratio">
{for $c in map:keys($src:rtype)
return
if ($section/tls:item[@type='search-ratio']/@value = $c) then
<option value="{$c}" selected="true">{$src:rtype?($c)}</option> 
else
<option value="{$c}">{$src:rtype?($c)}</option> 
}
</select>
<b title="Cutoff value used for the different display colors.">Select cutoff value {data($section/tls:item[@type='search-cutoff']/@value)}</b>
<select class="form-control chn-font" id="search-cutoff">
{for $c in $src:cutoff
return
if ($section/tls:item[@type='search-cutoff']/@value = $c) then
<option value="{$c}" selected="true">{$c}</option> 
else
<option value="{$c}">{$c}</option> 
}
</select>
<button type="button" class="btn btn-primary" onclick="save_sset('search-ratio,search-cutoff')">Save Settings</button>
<button type="button" class="btn btn-primary" onclick="window.location.reload(true)">Update Page</button>
</p>
};

(: query in dictionary :)
declare function src:dic-query($queryStr as xs:string?, $mode as xs:string?)
{
if (matches($queryStr, '^[A-Za-z]+')) then 
     <ul>{
     for $hit in collection($config:tls-data-root)//tei:div[@type='syn-func']
     let $head := data($hit/tei:head)
     where starts-with($head, $queryStr)
     order by $head
     return <li><a href="syn-func.html?uuid={$hit/@xml:id/string()}">{$hit/tei:head}</a></li>
     }</ul>
 else
  lsf:get-sw-by-concept($queryStr, "dic", "core", "")
};

(: query in translation :)
declare function src:tr-query($queryStr as xs:string?, $mode as xs:string?, $stextid as xs:string?)
{
  let $user := sm:id()//sm:real/sm:username/text()
  let $dataroot := ($config:tls-translation-root, $config:tls-user-root || $user || "/translations")
  let $w := collection($dataroot)//tei:seg[contains(. , $queryStr)]
  for $a in $w
  let $textid := tokenize(substring-before(tokenize(document-uri(root($a)), "/")[last()], ".xml"), "-")[1]
  , $filter := if (string-length($stextid) > 0) then $textid = $stextid else true()
  where $filter
  return $a
};

(: paragraph based query :)
declare function src:ngram-query($queryStr as xs:string?, $mode as xs:string?, $search-type as xs:string?, $stextid as xs:string?, $cat as map(*)?)
{ 
    let $dataroot := for $c in  ($config:tls-data-root, $config:tls-texts-root, $config:tls-user-root ) return collection($c) 
    , $qs := tokenize($queryStr, "[\s;]")
    , $user := sm:id()//sm:real/sm:username/text()
    , $sm := xs:int(lus:get-settings()//tls:item[@type="search-sortmax"]/@value)
    , $sortmax := if ($sm) then $sm else $src:sortmax
    , $ratings := doc($config:tls-user-root || $user || "/ratings.xml")//text
    , $user-dates-doc := $config:tls-user-root || $user || "/textdates.xml"
    , $dates := 
        if (exists(doc($user-dates-doc)//data)) then 
         doc($user-dates-doc)//data 
        else 
        doc($config:tls-texts-meta  || "/textdates.xml")//data
     (: HACK: if no login, use date mode for sorting :)
    , $mode := if ($user = "guest") then "date" else $mode
    , $pmatches := 
      if  (count($qs) > 1) then 
         ($dataroot//tei:p[ngram:wildcard-contains(., $qs[1]) and ngram:wildcard-contains(., $qs[2])] |
         $dataroot//tei:lg[ngram:wildcard-contains(., $qs[1]) and ngram:wildcard-contains(., $qs[2])])
      else
       (: 2022-02-24 for one char searches, go only in tls texts; this needs more discussion... :)
       if ($search-type = $src:search-one-text) then 
        ($dataroot//tei:TEI[@xml:id=$stextid]//tei:p[ngram:wildcard-contains(., $qs[1])] |
        $dataroot//tei:TEI[@xml:id=$stextid]//tei:lg[ngram:wildcard-contains(., $qs[1])])
       else (: 2023-06-01 disabling this temporarily  :)
        if (string-length($qs[1]) < -1) then
         (collection($config:tls-texts-root || "/tls")//tei:p[ngram:wildcard-contains(., $qs[1])],
         collection($config:tls-texts-root || "/tls")//tei:lg[ngram:wildcard-contains(., $qs[1])])
        else
         ( ($dataroot)//tei:p[ngram:wildcard-contains(., $qs[1])] | 
          $dataroot//tei:lg[ngram:wildcard-contains(., $qs[1])])
    (:  , $sethits := session:set-attribute($src:SESSION || ".totalhits", count($pmatches)):)
(:    , $matches := 
       (\: this messes up the search display, disabling for now :\)
       if (contains($queryStr, ";xx")) then 
          for $s in $pmatches//tei:seg
          return
           if (matches($s, $qs[1]) or matches($s, $qs[2])) then
              $s else ()
       else $pmatches:)
    , $cmatches :=   if (count(map:keys($cat)) > 0) then src:facets-filter-hits($pmatches, $cat) else $pmatches
    , $hit-res := if (count($cmatches) > $sortmax and $sortmax > 0) then $cmatches else
    for $hit in $cmatches
     let $textid := substring-before(tokenize(document-uri(root($hit)), "/")[last()], ".xml"),
(:     let $textid := tlslib:get-metadata($hit, "textid"),:)
      (: for the CHANT text no text date data exist, so we use this flag to cheat a bit :)
      $flag := substring($textid, 1, 3),
      $filter := 
       if ($search-type = $src:search-one-text) then $stextid = $textid 
       else 
       if ($search-type = $src:search-tr-lines) then 
         let $x := "#" || $hit/@xml:id
         return collection($config:tls-translation-root)//tei:seg[@corresp=$x]
       else true(),
      $r := 
       if ($mode = "rating") then 
         (: the order by is ascending because of the dates, so here we inverse the rating :)
         if ($ratings[@id=$textid]) then - xs:int($ratings[@id=$textid]/@rating) else 0
       else
        switch ($flag)
         case "CH1" return 0
         case "CH2" return 300
         case "CH7" return 700
         case "CH8" return -200
         default return
          if (string-length($dates[@corresp="#" || $textid]/@notafter) > 0) then tu:index-date($dates[@corresp="#" || $textid]) else 0
(:    let $id := $hit/ancestor::tei:TEI/@xml:id :)     
    order by $r ascending
    where $filter
    return $hit 
   return
   map{"hits" :  $hit-res, "all-hits" : $pmatches}
};




declare function src:title-query($query, $mode){
let $dataroot := ($config:tls-texts-root, $config:tls-user-root)
for $t in collection($dataroot)//tei:titleStmt/tei:title[not(@subtype = "tls-shortcut")][contains(., $query)]
return $t
};

declare function src:create-query($queryStr as xs:string?, $mode as xs:string?)
{
<query>
    {
    if ($mode eq 'any') then 
        for $term in tokenize($queryStr, '\s')
        return
        <term occur="should">{$term}</term>
    else if ($mode eq 'all') then
        for $term in tokenize($queryStr, '\s')
        return
        <term occur="must">{$term}</term>
    else if ($mode eq 'phrase') then
        <phrase>{$queryStr}</phrase>
    else 
        <near>{$queryStr}</near>
    }
</query>
};

declare
%templates:default("type", "")  (: type is only relevant for advanced search starting from the search landing page for non-Kanji generell search :)
function src:show-hits-h1($node as node()*, $map as map(*),  $type as xs:string){
let $st :=  try {if (string-length($type) > 0) then map:get($config:search-map, $map?search-type) || "/" || map:get($config:lmap, $type) else map:get($config:search-map, $map?search-type)} catch * {'texts'}
return
(if ($map?search-type = $src:search-bib ) then () else
 if ($map?search-type = $src:ngtype) then (
 <h1 id="search-results-top">Searching in <strong>{if (count(map:keys($map?cat)) > 0) then string-join(for $c in map:keys($map?cat) return lmd:cat-title($map?cat?($c)), " / ") else $st}</strong> for <mark class="chn-font">{$map?query}</mark></h1>
) else
 if ($map?search-type = $src:search-trans) then (
 <h1 id="search-results-top">Searching in <strong>{$st}</strong>{if (string-length($map?textid) > 0) then " for " || lu:get-title($map?textid) else ()} for <mark class="chn-font">{$map?query} </mark> </h1>
) else
 if ($map?search-type = $src:textlist) then
   if (not(src:textlist-allowed())) then
    <h1 id="search-results-top">Text list</h1>
   else
    let $count := count($map?hits)
    return 
    if($count >0) then
     <h1 id="search-results-top">Catalog  {if (count(map:keys($map?cat)) > 0) then "excerpt for subcategory " || string-join(for $c in map:keys($map?cat) return lmd:cat-title($map?cat?($c)), " / ") else ()}
     <span>({$count} items)</span> </h1>
    else src:textlist-doc()
 else
<div id="search-results-top">
<h1>Searching in <strong>{$st}</strong> for <mark class="chn-font">{$map?query}</mark></h1>

<p>Time: {util:system-dateTime() - $map?s-time}</p>
</div>
)
};

declare
%templates:default("start", 1)
%templates:default("type", "")  (: type is only relevant for advanced search starting from the search landing page for non-Kanji generell search :)
function src:show-hits-h4($node as node()*, $model as map(*), $start as xs:int, $type as xs:string){
let $query := $model?query
  , $map := session:get-attribute($src:SESSION || ".types")
  , $cnt := if (string-length($type) > 0) then count(map:get($map, $type)) else count($model?hits)
  , $sm := xs:int(lus:get-settings()//tls:item[@type="search-sortmax"]/@value)
  , $sortmax := if ($sm or $sm = 0) then $sm else $src:sortmax
return
(: if type = 10 do not display here :) 
if ($model?search-type = ($src:search-bib, $src:textlist)) then () else 
<div id="search-results-count">
<h4>Found {$cnt} {if ($cnt = 1) then " match" else " matches"}, <span>showing {$start} to {min(($cnt, $start + $model?resno -1))}</span></h4>
{if (count($model?hits) < $sortmax or $sortmax < 1) then () else
 <div class="row">
 <div class="col-md-7">
 <p class="bg-warning" onclick="show_dialog('update-setting', {{'setting': 'search-sortmax', 'value': '{$sortmax}', 'hint': 'This is the number of hits beyond which searching will be disabled. The current value is {$sortmax}. Enter 0 to switch off the disabling.'}})">Sorting is disabled, since we have more than {$sortmax} hits. <br/>Select a facet from the display to the left to filter and reduce the number of hits and apply sorting or click here to change the setting.</p>
 </div>
 </div>
}  
 </div>
};


declare function src:find-similar-segments($inp-seg){
 let $uuid :=  "uuid-" || util:uuid()
 let $seg := typeswitch($inp-seg)
              case element(*) return $inp-seg
              default return lu:get-seg($inp-seg)
 let $s := string-join(for $t in $seg return $t/text())
 let $ng := for $i in 1 to string-length($s) 
             let $n := substring($s, $i, 2)
             where string-length($n) > 1
             return $n
 , $ns :=  count($ng) div 2
 , $ret1 :=  for $q in $ng 
   for $r in collection($config:tls-texts-root)//tei:p[ngram:contains(.,$q)]
      for $sg in util:expand($r)//exist:match/ancestor::tei:seg
        let $id := $sg/@xml:id
      , $grp := $id[1]
      group by $grp
      order by count($id) descending
      where count($id) > $ns and not($id = $seg/@xml:id)
      return $sg[1]
 return
 <ul><li>Total:<span class="btn badge badge-light">{count($ret1)}</span></li>{(
 for $rs at $pos in $ret1 
   let $text := string-join($rs//text())
   group by $text
   let $cnt := count($rs)
   order by $cnt descending
 return 
  if ($cnt > 1) then
  <li cnt="{$cnt}" t="{$text}">{$text}
  <button title="Click to show" class="btn badge badge-light" type="button" 
      data-toggle="collapse" data-target="#list-{$pos[1]}">{$cnt}</button>
      <ul class="collapse"  id="list-{$pos[1]}">{
          src:show-result-segs(
           for $r in $rs
           let $o := data($r/@xml:id)
           order by $o
           return $r, "list")}</ul></li>
 else 
 src:show-result-segs($rs, "list")
 , if (lpm:can-use-linked-items()) then 
 <li> <span class="btn" onclick="show_new_link_dialog('{$uuid}')">Link selected items to this line</span></li> else ()
 )}</ul>
};

declare function src:show-result-segs($segs as node()*, $type as xs:string){
 for $seg in $segs
    let $cseg := collection($config:tls-texts-root)//tei:seg[@xml:id=$seg/@xml:id]
    let $title := lmd:get-metadata($cseg, "title")
    , $head := lmd:get-metadata($cseg, "head")
    , $textid := lmd:get-metadata($cseg, "textid")
    , $dsegs := (lu:next-n-segs($cseg/@xml:id, -5), $cseg, lu:next-n-segs($cseg/@xml:id, 5))
    return
    if ($type = 'list') then
    <li>{ if (lpm:can-use-linked-items()) then 
<input class="form-check-input" type="checkbox" name="res-check" value="" id="res-{$cseg/@xml:id}"/> else ()}<strong><a href="textview.html?location={$cseg/@xml:id}">{$title}・{$head}</a>　</strong>
    {    
    for $s at $pos in $dsegs
    return
    if ($s/@xml:id = $cseg/@xml:id) then
    <mark>{lrh:proc-seg($s, map{"punc" : true()})}</mark>
    else
    lrh:proc-seg($s, map{"punc" : true()})
    }</li>
    else ()
};

(: for a $hit, we find the value associated with the requested genre :)
 (: 2023-06-03 this is duplicated with tlslib, which is more evolved. remove here! :)
declare function src:facets-get-metadata($hit, $field){
    let $header := $hit/ancestor-or-self::tei:TEI/tei:teiHeader
    return
        switch ($field)
            case "textid" return $header/parent::tei:TEI/@xml:id
            case "title" return 
                string-join((
                    $header//tei:msDesc/tei:head, $header//tei:titleStmt/tei:title[not(@subtype = "tls-shortcut")][@type = 'main'],
                    $header//tei:titleStmt/tei:title[not(@subtype = "tls-shortcut")]
                ), " - ")
            case "kr-categories"
            case "tls-internal"
            case "tls-dates"
            case "tls-regions" return 
                let $res := for $t in $header//tei:textClass/tei:catRef[@scheme="#"||$field]/@target return substring($t, 2)
                return
                if (string-length(string-join($res)) > 0) then $res else "notav"
            case "extent" return
                $header//tei:extent/tei:measure[@unit="char"]/@quantity
            case "genre" return ()
            default return ()
};


(: We receive the result-set and calculate the count on the nodes 
@hits is the result set
@genre is the desired genre 
:)

declare function src:facets-map($hits, $genre){
    map:merge(
    for $h in $hits
    let $md := src:facets-get-metadata($h, $genre)
     for $m in $md
     let $grp := $m
    group by $grp
    where string-length($grp) > 0
    return
    map:entry($grp, count($m))
    )
};

declare function src:facets-add-n($n, $map){
  typeswitch ($n)
  case element(tei:category) return
   let $id := $n/@xml:id
   return
    element {QName(namespace-uri($n),local-name($n))} {
    $n/@* except $n/@n,
    if ($map?($id)) then attribute n {$map?($id)} else (),
    for $nn in $n/node() return src:facets-add-n($nn, $map)}
  case element(*)
   return $n
  default return $n
};

declare function src:facets-sum-n($n, $map){
  typeswitch ($n)
  case element(tei:category) return
   let $id := $n/@xml:id
   , $nv := if ($n/@n) then xs:int($n/@n) else 0
   , $sum := sum(($nv, for $s in $n//tei:category/@n return xs:int($s)))
   return
    element {QName(namespace-uri($n),local-name($n))} {
    $n/@* except $n/@sum,
    if ($n/tei:category) then if ($sum > $nv) then attribute sum {$sum} else () else (),
    for $nn in $n/node() return src:facets-sum-n($nn, $map)}
  case element(*)
   return $n
  default return $n
};

(: sum of characters on the same level :)
declare function src:lev-sum($node){
let $p := $node/parent::tei:category
, $cn := $p/tei:category
, $s := sum(for $t in $cn return 
    if ($t/@sum) then xs:int($t/@sum)
    else if ($t/@n) then xs:int($t/@n) 
    else 0)
   return $s
};

declare function src:facets-ratio($n, $map){
  typeswitch ($n)
  case element(tei:category) return
   let $sum := src:lev-sum($n)
   , $this := if ($n/@sum) then xs:int($n/@sum) else if ($n/@n) then xs:int($n/@n) else 0
   , $cur-ratio := if ($this > 0 and $sum > 0) then $this div $sum else ()
   return
    element {QName(namespace-uri($n),local-name($n))} {
    $n/@* except ($n/@res-ratio, $n/@cur-ratio),
    switch($map?key)
    case "chars" return
        if ($cur-ratio and $n/@chars-ratio) then attribute res-ratio {$cur-ratio div xs:float($n/@chars-ratio)} else () 
    case "segs" return
        if ($cur-ratio and $n/@segs-ratio) then attribute res-ratio {$cur-ratio div xs:float($n/@segs-ratio)} else () 
    case "cur" return
        if ($cur-ratio) then attribute cur-ratio {$cur-ratio} else () 
    default return ()
    ,
    for $nn in $n/node() return src:facets-ratio($nn, $map)}
  case element(*)
   return $n
  default return $n
};

(: unused?! 2023-06-27 :)
declare function src:facets-ratio-other($n){
  typeswitch ($n)
  case element(tei:category) return
   let $sum := src:lev-sum($n)
   , $this := if ($n/@chars-sum) then xs:int($n/@chars-sum)
    else if ($n/@chars) then xs:int($n/@chars) 
    else 0
   return
    element {QName(namespace-uri($n),local-name($n))} {
    $n/@* except $n/@ratio,
    if ($this > 0 and $sum > 0) then attribute ratio {$this div $sum} else () ,
    for $nn in $n/node() return src:facets-ratio-other($nn)}
  case element(*)
   return $n
  default return $n
};



declare function src:facets-prune($n){
  typeswitch ($n)
  case element(tei:category) return
   if ($n/@n or xs:int($n/@sum) > 0 ) then 
    element {QName(namespace-uri($n),local-name($n))} {
    $n/@* ,
    for $nn in $n/node() return src:facets-prune($nn)}
    else ()
  case element(*)
   return $n
  default return $n
};

declare function src:facets-table($node, $map, $baseid, $url, $state){
  <div  id="{$baseid}--table">
  <table class="table table-bordered">
<tr>
<td>Category</td>
<td>Texts</td>
<td>Sum</td>
<td>Matches</td>
<td>MF</td>
<td>ICF</td>
<td>MF / ICF</td>
<td>ISF</td>
<td>MF / ISF</td>
</tr>
  {
  for $n in $node/node()
  return
  typeswitch ($n)
  case element(tei:category) return 
    let $hx := $n/tei:catDesc/text()
    return
  src:facets-table-row($n, $baseid, $url)
  default return ()
  }</table>
  </div>
};

declare function src:facets-table-row($n, $baseid, $url){
(<tr>
<td>{data($n/@xml:id)}　{$n/tei:catDesc/text()}</td>
<td>{data($n/@docs)}</td>
<td>{data($n/@sum)}</td>
<td>{data($n/@n)}</td>
<td>{data($n/@cur-ratio)}</td>
<td>{data($n/@chars-ratio)}</td>
<td>{xs:float($n/@cur-ratio) div xs:float($n/@chars-ratio)}</td>
<td>{data($n/@segs-ratio)}</td>
<td>{xs:float($n/@cur-ratio) div xs:float($n/@segs-ratio)}</td>
</tr>
,
if ($n/tei:category) then 
    for $c in $n/tei:category
    return src:facets-table-row($c, $baseid, $url)
else ()

)
};


(: convert the pruned category tree to HTML for jstree :)
declare function src:facets-html($node, $map, $baseid, $url, $state){
    let $co := xs:float(lus:get-settings()//tls:item[@type="search-cutoff"]/@value)
    , $cutoff := if ($co) then $co else $src:cutoff[1]
  return
  <div  id="{$baseid}--chartree">
  <ul>{
  for $n in $node/node()
  return
  typeswitch ($n)
  case element(tei:category) return 
    let $hx := $n/tei:catDesc/text()
    return
    ((:<span class="anchor" id="{$baseid}--head">YY</span>,
    <h3>YY{if (string-length($hx) > 0) then $hx else "Not assigned"}</h3>
    ,
:)    <div class="collapse {if ($state='closed') then () else 'show'}" id="{$baseid}--body">
    {src:facets-html-node($n, $baseid, $url, $cutoff)}
    {if ($n/preceding-sibling::tei:catDesc[@rend='top'] and not ($n/following-sibling::tei:category)) then
      if ($map?notav) then 
       if (string-length($url) > 0) then 
         if (contains($url, "filter=")) then   
         <li id="{$baseid}---notav"><a href="{$url};{$baseid}:notav" onclick="#">Not assigned <span>{$map?notav}</span></a></li>
        else
         <li id="{$baseid}---notav"><a href="{$url}&amp;filter={$baseid}:notav" onclick="#">Not assigned <span>{$map?notav}</span></a></li>
       else
        <li id="{$baseid}---notav">Not assigned</li>
       else ()
      else ()
    }    
    </div>)
  case element(tei:catDesc) return 
    let $hx := $n/text()
    return
    if ($n/@rend = "top") then 
    (<span class="anchor" id="{$baseid}--head">XX</span>,
    <h3 data-toggle="collapse" data-target="#{$baseid}--body">{if (string-length($hx) > 0) then $hx else "Not assigned"}</h3>)
    else ()
  default return $n
  }
  </ul></div>
};


declare function src:facets-html-node($n, $baseid, $url, $cutoff){
   if ($n/@rend="textid") then () else
   <li id="{$baseid}---{$n/@xml:id}">
   {if (string-length($url) > 0) then 
   <span>
    {if (contains($url, "filter=")) then   
   <a title="Click here to filter on this category" class="mr-2 ml-2" href="{$url};{$baseid}:{$n/@xml:id}">{$n/tei:catDesc/text()}</a>
    else 
   <a title="Click here to filter on this category" class="mr-2 ml-2" href="{$url}&amp;filter={$baseid}:{$n/@xml:id}">{$n/tei:catDesc/text()}</a>
   }
   {if ($n/@sum) then <span title="Aggregate over this and lower levels" class="badge badge-primary">{data($n/@sum)}</span> else ()}
   {if ($n/@n) then <span title="Count on this level only" class="badge badge-secondary">{data($n/@n)}</span> else ()}
   {  if ($n/@res-ratio) then (<span>　</span>,
     let $r := (xs:float($n/@res-ratio))
     , $f := format-number($r, "##.#")
     return
     if ($r > (1 + $cutoff)) then
       <span title="{$n/@res-ratio}: &#xA;This result is larger than expected" data-ratio="{$n/@res-ratio}" class="rat badge-danger">{$f}</span>
     else 
      if ($r < (1 - $cutoff)) then 
      <span title="{$n/@res-ratio}: &#xA;This result is smaller than expected" data-ratio="{$n/@res-ratio}" class="rat badge badge-warning">{$f}</span>
      else
      <span title="{$n/@res-ratio}: &#xA;This result is in the expected range" data-ratio="{$n/@res-ratio}" class="rat badge badge-success">{$f}</span>)
   else () 
   
   }
   </span>
   else 
   (<span><span class="md2">{$n/tei:catDesc/text()}</span>　(<small class="md-2 text-muted">{data($n/@xml:id)}</small>)</span>
(:   ,if (string-length($n/@sum) > 0) then <p>{data($n/@sum)}</p> else ():)
   )
   }
   {if ($n/tei:category) then 
    <ul>{for $c in $n/tei:category
    return src:facets-html-node($c, $baseid, $url, $cutoff )}</ul>
    else ()
   }</li>
};

declare function src:catx-title($cat){
doc($config:tls-texts-taxonomy)//tei:category[@xml:id=$cat]/tei:catDesc/text()
};

declare function src:facets($node as node()*, $model as map(*), $query as xs:string?, $mode as xs:string?, $search-type as xs:string?, $textid as xs:string?){
 if ($search-type = $src:textlist and not(src:textlist-allowed())) then
  <div class="col-md-3" id="facets"/>
 else (
 (: query=國語&start=1&search-type=1&textid=KR2o0001&mode=# :)
  let $umode := if (string-length($mode) > 0) then "&amp;mode="||$mode else ""
  , $utextid := if (string-length($textid) > 0) then "&amp;textid="||$textid else ""
  , $fkeys := map:keys($model?cat)
 , $uxfilter := if (count($fkeys) > 0) then "&amp;filter=" || string-join(for $c in $fkeys return $c||":"||$model?cat?($c), ";") else ""
 , $url := "search.html?query="||$query||"&amp;search-type="||$search-type || $umode || $utextid 
 , $user := sm:id()//sm:real/sm:username/text()
 , $tabexists := try {collection($config:tls-data-root || "/notes/search/")//tei:div[@q=$query] } catch * {()}
 , $uuid := if ($tabexists) then ($tabexists/@xml:id)[1] else "uuid-" || util:uuid()
 , $coll := if ($tabexists or $user = 'guest') then () else try {dbu:ensure-collection($config:tls-data-root || "/notes/search/" || substring($uuid, 6, 1))} catch * {()}
 , $sset := lus:get-settings()//tls:section[@type="search"]
 , $rtype := if ($sset/tls:item[@type='search-ratio']) then $sset/tls:item[@type='search-ratio']/@value else "None"

 return
        switch ($search-type)
           case $src:textlist return 
            let $hits := collection($config:tls-texts-root)//tei:TEI
            let $genres := ("tls-internal", "tls-dates", "kr-categories")
            return
            <div class="col-md-3">
              <h1>TLS Text list</h1>
              <p>There are currently <mark>{count($hits)}</mark> texts available. <br/>Please click on the links in the list below to browse the titles or search for titles in the search box.</p>
              <div>
                {for $g in $genres
(:                            , $g := "kr-categories":)
            let $map := src:facets-map($hits, $g)
            , $tax := doc($config:tls-texts-taxonomy)//tei:category[@xml:id=$g]
            , $tree :=  src:facets-add-n($tax, $map) => src:facets-sum-n($map) 
            , $ufilter := if (count($fkeys) > 0) then "&amp;filter=" || string-join(for $c in $fkeys where not ($c = $g) return $c||":"||$model?cat?($c), ";") else ""
            , $furl := $url || $ufilter
            return
                src:facets-html($tree, $map, $g, $furl, "closed" )}
              </div>
            </div>   
           case $src:search-texts 
           case $src:search-one-text
           case $src:search-tr-lines
           case $src:search-tabulated return 
            let $genres := ("tls-dates", "kr-categories")
           return 
           <div class="col-md-3" id="facets-top">
            <h1>Facets</h1>
            <div id="search-settings-details">
            <h3 data-toggle="collapse" data-target="#search-details" class="badge badge-light">Configure...</h3>
            <div id="search-details" class="collapse">
            <p>Time: {util:system-dateTime() - $model?s-time}</p>
            <p>Total number of hits: {count($model?totalhits)}</p>
            {if ($sset) then src:src-options($sset) else ()}
            {if (count($fkeys) = 0 and ($tabexists or $coll)) then  <p><a href="#" onclick="showtab('{$uuid}')">Result matrix</a></p> else ()}
            </div>
            </div>
            <p>{if (count($fkeys) > 0) then <span title="To release filters find 'Click here to display all matches' in the center of the page">Applied filters: <br/>
            {string-join(for $f in $fkeys return lmd:cat-title($model?cat?($f)), " / ")}
            </span>
            else ()}</p>{
            for $g in $genres
            let $map := src:facets-map($model?totalhits, $g)
            , $tax := doc($config:tls-texts-taxonomy)//tei:category[@xml:id=$g]
            , $ufilter := if (count($fkeys) > 0) then "&amp;filter=" || string-join(for $c in $fkeys where not ($c = $g) return $c||":"||$model?cat?($c), ";") else ""
            , $furl := $url || $ufilter
            , $tree :=  src:facets-add-n($tax, $map) => src:facets-sum-n($map) => src:facets-prune()
            , $tab := if ($g = "tls-dates") then () else for $k in ("cur") return
                      let $st := src:facets-ratio($tree, map{"key" : $k})
                      
                      let $tt := if (count($fkeys) > 0) then () else 
                      <div xml:id="{$uuid}" xmlns="http://www.tei-c.org/ns/1.0" resp="#{$user}" modified="{current-dateTime()}" q="{$query}"><head>{$query}, {$k}</head><p>Total number of hits: {count($model?totalhits)}</p><ab>{$st}</ab>{src:facets-table($st, $map, $g, $furl, "open" )}</div>
                      return if ($tt and $coll) then try{xmldb:store($coll, $uuid || ".xml", $tt)} catch * {()} else ()
            , $tree2 := if ($rtype="None") then $tree else src:facets-ratio($tree, map{"key" : $rtype})
            return
            <div>
            {
            src:facets-html($tree2, $map, $g, $furl, if ($g = 'kr-categories') then "open" else "closed")}
            </div>
           }</div>
         default return 
         <div class="col-md-1">
         </div>
 )
};

(: apply the filter to the result set 
TODO: add the metadata to result set in src:ngram-query
 let $cats := for $genre in map:keys($cat) 
               let $c := $cat?($genre)
               return
               if ($c = 'notav') then $c else src:facets-expand-cat($genre, $c)
 return 
:)

declare function src:facets-filter-hits($hits, $genre, $cat){
 let $cats := if ($cat = 'notav') then $cat else src:facets-expand-cat($genre, $cat)
 return 
 for $h in $hits
   let $md := src:facets-get-metadata($h, $genre)
   where $md = $cats
   return $h
};

(: apply the filter sequentially :) 
declare function src:facets-filter-hits($hits, $cat){
  let $fkeys := map:keys($cat)
  return
  if (count($fkeys) > 0) then 
    let $genre := $fkeys[1]
    , $c := $cat?($genre)
    , $h := src:facets-filter-hits($hits, $genre, $c)
    , $m := map:remove($cat, $genre)
    return 
     src:facets-filter-hits($h, $m)
  else
    $hits
};

(: get the full set of relevant category ids :)

declare function src:facets-expand-cat($genre, $cat){
let $tax := doc($config:tls-texts-taxonomy)//tei:category[@xml:id=$genre]//tei:category[@xml:id=$cat]
return
(data($tax/@xml:id), for $t in $tax//tei:category return data($t/@xml:id))
};

(: only add to query if set :)

declare function src:maybe-query($type, $item){
 if ($item instance of xs:string) then
   if (string-length($item)>0) then "&amp;"||$type||"="||$item else ()
 else 
   if ($item instance of map()) then 
     if (count(map:keys($item)) > 0) then "&amp;filter=" || string-join(for $c in map:keys($item) return $c||":"||$item?($c), ";")
    else ()
   else ()
};

(:~
 : This is also called from search.html, nested within src:query. 
 : Paged result display is achieved here.
 : Search type 5 is "limit search to text id"
 : Search type 6 is "Search only in text lines with translation"
 : 7 is title search
 : 8 is search results tabulated by text id
:)


declare 
%templates:default("start", 1)
%templates:default("type", "")  (: type is only relevant for advanced search starting from the search landing page for non-Kanji generell search :)
%templates:default("mode", "")   (: for text display sort by date or rating :)
%templates:default("search-type", "1")
%templates:default("textid", "")
%templates:default("genre", "")
%templates:default("cat", "")
function src:show-hits($node as node()*, $model as map(*), $start as xs:int, $type as xs:string, $mode as xs:string, $search-type as xs:string, $textid as xs:string?, $filter as xs:string?)
{
let $query := $model?query
    ,$iskanji := if (string-length($query)>0) then lu:iskanji($query) else ()
    ,$title := if (string-length($textid) > 0) then lu:get-title($textid) else ()
    (: no of results to display :)
    ,$resno := $model?resno
    ,$map := session:get-attribute($src:SESSION || ".types")
    ,$user := sm:id()//sm:real/sm:username/text()
    ,$qs := tokenize($query, "[\s;]")
    ,$q1 := substring($qs[1], 1, 1)
    ,$rat := "Go to the menu -> Browse -> Texts to rate your favorite texts."
    ,$burl := "search.html?query="||$query||"&amp;search-type="||$search-type || src:maybe-query("textid",$textid) || src:maybe-query("cat",$model?cat)
    ,$hitcount := count($model?hits)
    ,$qc := for $c in string-to-codepoints($query) 
       where $c > 255
       return  codepoints-to-string($c)
    return
    if ($mode = "group-by" (: or ($hitcount > 400 and $hitcount < 5000) :)   ) then 
       src:show-group-by-results(map{"hits": $model?hits, "query": $model?query, "textid" : $textid})
    else
    switch ($search-type)
    case $src:search-advanced return
       src:advanced-search($query, $mode)
    case $src:search-bib return 
       bib:biblio-search($query, $mode, $textid)
    case $src:search-titles return
      src:show-title-results(map{"hits": $model?hits, "query" : $query})
    case $src:search-tabulated return 
      let $p := src:search-top-menu($search-type, $query, 0, "", 0, $textid, $qc, $hitcount, $map?mode)
      return
      src:show-tab-results(map{"p": $p, "hits" : $model?hits, "mode" : $map?mode, "query":$query}) 
    case $src:search-texts 
    case $src:search-one-text
    case $src:search-trans
    case $src:search-tr-lines return
(:     let $hits := $model?hits:)
     let $hits := if (count(map:keys($model?cat)) > 0) then src:facets-filter-hits($model?hits, $model?cat) else $model?hits
     let $txtmatchcount := (: count(for $h in $model?hits let $x := $h/@xml:id where starts-with($x, $textid) return $h) :) 0
     , $trmatch := (:count(for $h in $model?hits let $x := "#" || $h/@xml:id
                   return collection($config:tls-translation-root)//tei:seg[@corresp=$x]):) 0
    , $p :=     <p>
     {if ($start = 1) then      
      src:search-top-menu($search-type, $query, $txtmatchcount, $title, $trmatch, $textid, $qc, count($hits), $mode) else () }
     { if ($user = "guest") then () else
       if ($mode = "rating") then 
    ("&#160;Sorting by text rating. " , <a class="btn badge badge-light" href="{$burl}&amp;start=1&amp;mode=date">Click here to sort by text date instead. </a> )
     else
     if ($search-type = $src:search-trans) then () else 
    ("&#160;Sorting by text date. " , <a class="btn badge badge-light" href="{$burl}&amp;start=1&amp;mode=rating" title="{$rat}">Click here to sort your favorite texts first. </a>)}</p>
    , $nav := <nav aria-label="Page navigation">
  <ul class="pagination">
    <li class="page-item"><a class="page-link {if ($start = 1) then "disabled" else ()}" href="{$burl}&amp;start={$start - $resno}{src:maybe-query("mode", $mode)}">&#171;</a></li>
    <li class="page-item"><a class="page-link" href="{$burl}&amp;start={$start + $resno}{src:maybe-query("mode", $mode)}">&#187;</a></li>
  </ul>
</nav>
     return 
     try {
     src:show-text-results(map{"p" : $p, "nav": $nav, "hits": $hits, "start" : $start, "resno" : $resno, "q1" : $q1, "query": $query, "search-type" : $search-type }) } catch * {()}
    case $src:textlist return 
     if (src:textlist-allowed()) then
      src:show-catalog-results($model)
     else
      <div class="alert alert-warning">The complete list of texts is only available to logged-in users. Please log in to access it.</div>
    case $src:search-field return
     src:show-field-results(map{"hits": $model?hits, "map":$map, "query" : $query, "search-type" : $search-type, "type" : $type, "start" : $start, "resno" : $resno})
    case $src:search-dic return
     src:show-dic-results(map:merge(($model, map:entry("start",$start), map:entry("qc", $qc))))
    default return "Unknown search type",
    <div class="col-sm-0">{if (lpm:show-setting('wd', 'concept')) then wd:quick-search-form('title') else ()}</div>
};

declare function src:show-catalog-results($map as map(*)){
     for $h in $map?hits
       let $title := src:facets-get-metadata($h, "title")
       , $textid := src:facets-get-metadata($h, "textid")
       , $grp := subsequence(src:facets-get-metadata($h, "kr-categories"), 1, 1)
       group by $grp
       order by $grp
       return 
        for $g in $grp
        order by $g
        return 
         (<ul><span class="md-2 chn-font"><mark>{lmd:cat-title($g)}</mark></span>
         {
         for $t at $pos in $title 
         let $state := "closed"
         order by $textid[$pos]
         return
         
          <li><span class="badge badge-light"><a href="textview.html?location={$textid[$pos]}">{data($textid[$pos])}</a></span><span class="md-2 font-weight-bold chn-font">{$t}</span><span class="btn badge badge-light " data-toggle="collapse" data-target="#{$textid[$pos]}--body">
           <img class="icon "  src="resources/icons/octicons/svg/info.svg"/></span>
          <div class="collapse" id="{$textid[$pos]}--body">
          {tlslib:textinfo($textid[$pos])}
          </div>
          </li>
        }
        </ul>
        )
};

declare function src:search-top-menu($search-type, $query, $txtmatchcount, $title, $trmatch, $textid, $qc, $count, $mode) {
  switch($search-type)
(:  case "8":)
  case "3" return
       (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=3&amp;&amp;mode={$mode}">Click here to display all  matches</a>,<br/>)
  case "5" return
       (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=1&amp;textid={$textid}&amp;mode={$mode}">Click here to display all  matches</a>,<br/>)
  case "8" return
       (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=1&amp;textid={$textid}&amp;mode={$mode}">Click here to display all  matches</a>,<br/>)
  default return
   (if ($count < 6000) then 
    ( <a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=8&amp;textid={$textid}&amp;mode={$mode}">Click here to display matches tabulated by text</a>,<br/>) else (),
      
     if ($trmatch > 0 and not ($search-type="6")) then
     (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=6&amp;mode={$mode}">Click here to display only {$trmatch} matching lines that have a translation</a>,<br/>)
     else 
    (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=1&amp;mode={$mode}">Click here to display all  matches</a>,<br/>)
    ,
    
  if (string-length($title) > 0 and $txtmatchcount > 0) then 
    (<a class="btn badge badge-light" href="search.html?query={$query}&amp;start=1&amp;search-type=5&amp;textid={$textid}&amp;mode={$mode}">Click here to display only {$txtmatchcount} matches in {$title}</a>,<br/>)
  else ()
  ), 
  if ($search-type = "3") then () else tlslib:linkheader($qc),
   <br/>
     
};




(:      
 :)

declare function src:show-dic-results($map as map(*)){
    <div>
    <p>{if ($map?start = 1) then tlslib:linkheader($map?qc) else ()}</p>
    <div  id="show_text_results">
    <ul>
    {for $h at $c in map:get($map, "hits")
    return $h
    }
    </ul>
    </div>
    </div>    
};

declare function src:show-field-results($map as map(*)){
    if (string-length($map?type) > 0) then 
<div>{
      src:get-more($map?type, xs:int($map?start), $map?resno)}
    <nav aria-label="Page navigation">
      <ul class="pagination">
        <li class="page-item"><a class="page-link {if (xs:int($map?start) = 1) then "disabled" else ()}" href="search.html?query={$map?query}&amp;search-type={$map?search-type}&amp;type={$map?type}&amp;start={$map?start - $map?resno}">&#171;</a></li>
        <li class="page-item"><a class="page-link" href="search.html?query={$map?query}&amp;search-type={$map?search-type}&amp;type={$map?type}&amp;start={$map?start + $map?resno}">&#187;</a></li>
      </ul>
     </nav>
     </div>
    else  
    <div>
    <ul>{
      for $t in map:keys($map?map)
     order by $t
      return <li><a href="#{data($t)}-link" title="{data($t)}">{map:get($config:lmap, $t)}</a>, {count(map:get($map?map, $t))}</li>}</ul>
    {for $t in map:keys($map?map)
      let $hitcount := count(map:get($map?map, $t))
     order by $t
     return
     <div id="{data($t)}-link"><h4>{map:get($config:lmap, $t)} <span class="badge badge-light">{$hitcount}</span></h4>
     <ul>{      src:get-more($t, 1, 3) }
     </ul>
     { if ($hitcount > 3) then 
     <a href="search.html?query={$map?query}&amp;search-type={$map?search-type}&amp;type={$t}&amp;start=1">Show more...</a>
     else ()}
     </div>
     }
    </div>

};

declare function src:show-group-by-results($map as map(*)){
  let $seq := for $ss in $map?hits return string-join($ss) => normalize-space() => replace(' ', '')
  return
<div>{$map?p}
<div id="show-group-by-results">
{lgrp:group-collocation($seq, map{"key" : $map?query, "textid" : $map?textid, "cutoff" : 5, "level" : 1, "max-level": 4, "cnt": 999999})}
</div>
</div>
};

declare function src:show-text-results($map as map(*)){
    <div id="text_results_top">
    <div id="text_results_menu">{$map?p}</div>
    <div  id="show_text_results">
    <table class="table">
    {for $hx at $c in subsequence($map?hits, $map?start, $map?resno)
      for $h in if ($map?search-type=$src:search-trans) then $hx else try { util:expand($hx)//exist:match/ancestor::tei:seg } catch * {"x"}
      let $loc := if ($map?search-type=$src:search-trans) then substring($h/@corresp,2) else $h/@xml:id
      , $m1 := try { substring(($h/exist:match)[1]/text(), 1, 1) } catch * {"x"}
      , $cseg := collection($config:tls-texts-root)//tei:seg[@xml:id=$loc]
      , $head :=  lmd:get-metadata($cseg, "head")
      , $title := lmd:get-metadata($cseg, "title")
      , $textid := lmd:get-metadata($cseg, "textid")
      , $trid := lus:get-slot1-id($textid)
      , $tr := collection($config:tls-translation-root)//tei:TEI[@xml:id=$trid]//tei:seg[@corresp="#"||$h/@xml:id]
      where if ($map?search-type=$src:search-trans) then $m1 = $m1 else $m1 = $map?q1
    return
      <tr>
        <td class="chn-font">{$c + $map?start -1}</td>
        <td><a href="textview.html?location={$loc}&amp;query={$map?query}">{$title, " / ", $head}</a>
        <span class="btn badge badge-light " onclick="show_dialog('text-info', {{'textid': '{lmd:get-metadata($cseg, 'textid')}', 'title': '{$title}'}})" title="Information about this text">
           <img class="icon "  src="resources/icons/octicons/svg/info.svg"/></span>
        </td>
        {if ($map?search-type = $src:search-trans) then  
        (<td>{$cseg}</td>,<td>{$h}</td>) else
        <td class="chn-font">{ try { 
        for $sh in $h/preceding-sibling::tei:seg[position()<4] return lrh:proc-seg($sh,map{"punc" : true()}),
        lrh:proc-seg($h, map{"punc" : true()}),
        for $sh in $h/following-sibling::tei:seg[position()<4] return lrh:proc-seg($sh, map{"punc" : true()})} catch * {()}}
        {(: showing multiple translations only works if the filter above is off.  Make it customizable? :)
        if (exists($tr)) then ( for $t in $tr[position()<4] 
          let $ai := ltr:get-translation-css($t)
          , $aitit := if (contains($ai, 'ai')) then "Translation generated by AI" else ""
        return (<br/>,"..." , <span class="{$ai}" title="{$aitit}">{string-join($t, '')}</span> , "...") ) else ()
        } </td>
        }
        </tr>
    }
    </table>
    {$map?nav}
    </div>
    </div>

};


declare function src:show-tab-results($map as map(*)){
    <div><p>Found {count($map?hits)} matches, shown by text.<br/>
    {$map?p}
    </p><ul>{
    for $h in $map?hits
    let $loc := $h/ancestor::tei:TEI/@xml:id
    , $tit := $h/ancestor::tei:TEI//tei:titleStmt/tei:title[not(@subtype = "tls-shortcut")]/text()
    , $hcnt := count($h)
    group by $loc
    order by sum($hcnt) descending
    return
    <li><a href="search.html?query={$map?query}&amp;start=1&amp;search-type=5&amp;textid={$loc}&amp;mode={$map?mode}">{data($loc[1])}　{$tit[1]} </a>　{sum($hcnt)} match(es)</li>
    }
    </ul></div>
};

declare function src:textlist($cat as map(*)?){
 if (not(src:textlist-allowed())) then ()
 else if (count(map:keys($cat)) > 0) then 
  let $hit-res := collection($config:tls-texts-root)//tei:TEI//tei:body
  return
  src:facets-filter-hits($hit-res, $cat) 
 else ()
};

declare function src:show-title-results ($map as map(*)){
    <div><h2>Existing texts in TLS:</h2>
    <ul>{
    for $h in $map?hits
    let $loc := $h/ancestor::tei:TEI/@xml:id
    return
    <li><a href="textview.html?location={$loc}">{data($loc) || " " || data($h)}</a> 
    {if (lpm:show-setting('wd', 'concept')) then wd:display-qitems(data($loc),'title',data($h)) else ()}</li>}
    </ul>
    <h2>Texts in the Kanseki Repository:</h2>
    <ul>{
       for $w in 
       if (matches($map?query, "^[A-Z]"))  then  
          if (starts-with($map?query, "KR")) then 
            doc($config:tls-add-titles)//work[contains(@krid, $map?query)]
          else 
            doc($config:tls-add-titles)//work[altid[contains(., $map?query)]]
        else 
          doc($config:tls-add-titles)//work[title[contains(., $map?query)]]
      let $h :=  $w/title
      , $kid := data($w/@krid)
      , $tls := $w/@tls-added
      , $req := if ($w/@request) then <span id="{$kid}-req">　Requests: {count(tokenize($w/@request, ','))}</span> else ()
      , $but := ()
(:      , $but := <button type="button" class="btn btn-primary btn-sm" onclick="text_request('{$kid}')">Request for TLS</button>:)
      , $av := not($w/note) 
      order by $kid
      where string-length($kid) > 5
      return if ($tls) then 
           <li><a href="textview.html?location={$kid}">{data($kid) || " " || data($h)}</a> 
           {if (lpm:show-setting('wd', 'concept')) then wd:display-qitems(data($kid),'title',data($h)) else ()}
           </li>
            else
          <li>{if ($av) then $but else ()}　{$kid || " " || $h/text() || " "} <span class="text-muted"><small>{ string-join($w/altid, " / ")}</small></span>  {$req} 
           {if (lpm:show-setting('wd', 'concept')) then wd:display-qitems(data($kid),'title',data($h)) else ()}
           {if ($av) then 
             <span class="ml-2">{
              <a class="btn badge badge-light" target="kanripo" title="View {data($h)} in Kanseki Repository (External link)" style="background-color:paleturquoise" href="https://www.kanripo.org/text/{data($kid)}/">KR</a>}</span> 
            else ()}
           </li>
    }
    </ul>
 </div>
};


(:~ 
:)
declare %private function src:get-more($t as xs:string, $start as xs:int, $count as xs:int){
    let $map := session:get-attribute($src:SESSION || ".types")
     for $h in subsequence(map:get($map, $t), $start, $count)
(:      let $kwic := kwic:summarize($h, <config width="40"/>, app:filter#2),:)
    let $expanded := util:expand($h, "add-exist-id=all")
    return
    (: if there is more than one match, they could be expanded here. Maybe make this optional? 
    for the time being, disabled, thus expanding only one match:)
    for $match in subsequence($expanded//exist:match, 1, 1)
(:    let $kwic := kwic:summarize($hit, <config width="40"/>, app:filter#2):)
     let $kwic := src:get-kwic($match, <config width="40"/>, <a></a>),
      $root := $h/ancestor-or-self::tei:div[@type="concept" or @type="taxchar" or @type="syn-func" or @type="sem-feat"],
      $uplink := if ($root) then $root/@xml:id else (),
      $head := $root/tei:head/text()
      (: $h is a div element, so this does not seem to work... :)
     return
         <li>{if ($root) 
         then <strong>
         {
         if ($t = "syn-func" or $t = "sem-feat") then
         <a href="browse.html?type={$t}&amp;id=#{$uplink}" title="{substring-after(document-uri(root($h)), $config:tls-data-root)}"
         >{$head}</a>
         else if ($t = "taxchar") then
         <a href="char.html?id={$uplink}" title="{substring-after(document-uri(root($h)), $config:tls-data-root)}"
         >{$head}</a>
         else 
         <a href="concept.html?uuid={$uplink}#{$t}" title="{substring-after(document-uri(root($h)), $config:tls-data-root)}"
         >{$head}</a>
         }</strong> 
         else <strong>{substring-after(document-uri(root($h)), $config:tls-data-root)}#{$t}</strong>}
         {$kwic}</li>
};


declare function src:get-kwic($node as element(), $config as element(config), $link) {
  <tr>
    <td class="previous chn-font">...{$node/preceding::text()[fn:position() < 10]}</td>
    <td class="hi chn-font"><mark>
    {
      if ($link) then
        <a href="{$config/@link}">{$node/text()}</a>
      else
        $node/text()
    }
    </mark></td>
    <td class="following chn-font">{$node/following::text()[fn:position() < 10]}...</td>
  </tr>
};

declare function src:textlist-doc(){
   <div>
     <h1>TLS Text list</h1>
     <p>This page allows you to browse the contents of the TLS and discover what texts are available.  The texts are basically classified into the four traditional bibliographic categories.       However, the Daoist and Buddhist texts, which are usually part of the <i>KR3 子部</i> in the traditional classification are treated as top level categories, for a total of six top level categories, as shown in Table 1.
     </p>
<table id="orgca5db22" border="2" cellspacing="0" cellpadding="6" rules="groups" frame="hsides">
<caption class="t-above"><span class="table-number">Table 1:</span> The six top categories (as in the <a href="https://www.kanripo.org">Kanseki Repository</a>)</caption>

<colgroup>
<col  class="org-left" />

<col  class="org-left" />

<col  class="org-left" />
</colgroup>
<tbody>
<tr>
<td class="org-left">KR1</td>
<td class="org-left">經部 <i>Jing bu</i></td>
<td class="org-left">Confucian Classics (incl. music, dictionaries and elementary learning)</td>
</tr>

<tr>
<td class="org-left">KR2</td>
<td class="org-left">史部 <i>Shi bu</i></td>
<td class="org-left">Historiography and politics</td>
</tr>

<tr>
<td class="org-left">KR3</td>
<td class="org-left">子部 <i>Zi bu</i></td>
<td class="org-left">Masters, philosophers and treatises; medical and mathematical texts</td>
</tr>

<tr>
<td class="org-left">KR4</td>
<td class="org-left">集部 <i>Ji bu</i></td>
<td class="org-left">Anthologies (Poetry and Collected Writings)</td>
</tr>

<tr>
<td class="org-left">KR5</td>
<td class="org-left">道部 <i>Dao bu</i></td>
<td class="org-left">Daoist texts</td>
</tr>

<tr>
<td class="org-left">KR6</td>
<td class="org-left">佛部 <i>Fo bu</i></td>
<td class="org-left">Buddhist texts</td>
</tr>
</tbody>
</table>
     <p>In the classified catalog, the four categories have been folded into one (artificial) top level, in order to allow direct comparison to the Daoist and Buddhist texts.</p>
<h3>Usage</h3>
     <p>To access the classified catalog, <b>click on any of the links</b> shown to the left. </p>
     <p>If you are looking for a specific title, use the <b>search function in the upper right corner</b> and select "titles" from the dropdown selector.</p>
   </div>
};

declare function src:get-log-file(){
  let $user := sm:id()//sm:real/sm:username/text(),
  $today := substring-before(xs:string(current-dateTime()) , "T")
  , $doc-path := $config:tls-user-root|| $user || "/search-"||$today||".xml",
  $doc := if (not(doc-available($doc-path))) then 
    doc(xmldb:store($config:tls-user-root|| $user,  "/search-"||$today||".xml",
<TEI xmlns="http://www.tei-c.org/ns/1.0" xml:id="search-log-{$user}">
  <teiHeader>
      <fileDesc>
         <titleStmt>
            <title>Search log for {$user}</title>
         </titleStmt>
         <publicationStmt>
            <ab>published electronically as part of the TLS project at https://hxwd.org</ab>
         </publicationStmt>
         <sourceDesc>
            <p>Created by members of the TLS project</p>
         </sourceDesc>
      </fileDesc>
     <profileDesc>
        <creation>Initially created: <date>{current-dateTime()}</date> for {$user}.</creation>
     </profileDesc>
  </teiHeader>
  <text>
      <body>
      <div><head>Search Log</head>
      </div>
      </body>
  </text>
</TEI>))
    else doc($doc-path)
  return $doc
};



declare function src:advanced-search($query, $mode){
<div><h3>Advanced Search</h3>
</div>
};
