xquery version "3.1";

(:~
 : Library module for analyzing citations.
 :
 : @author Christian Wittern
 : @date 2024-11-05
 :)

module namespace lct="http://hxwd.org/citations";

import module namespace config="http://hxwd.org/config" at "../config.xqm";
import module namespace tu="http://hxwd.org/utils" at "../tlsutils.xql";
import module namespace lmd="http://hxwd.org/lib/metadata" at "metadata.xqm";
import module namespace lrh="http://hxwd.org/lib/render-html" at "render-html.xqm";
import module namespace ltx="http://hxwd.org/taxonomy" at "taxonomy.xqm";
import module namespace lpm="http://hxwd.org/lib/permissions" at "permissions.xqm";
import module namespace ltg="http://hxwd.org/tags" at "tags.xqm";

declare namespace tei= "http://www.tei-c.org/ns/1.0";
declare namespace tls="http://hxwd.org/ns/1.0";


declare variable $lct:perspectives := map{
'chars' : 'Characters',
'concept' : 'Concepts',
'users' : 'Contributors'
,"syn-func": "Syntactical Functions"
,"texts": "Texts"
};

(:, 'date' : 'Creation date' :)


declare variable $lct:grouping := map{
"diachronic" : "Diachronic", 
"by-diachronic" : "Diachronic(tree)", 
"by-char" : "By character", 
"concept" : "By Concept",
"by-concept" : "By Concept(tree)",
"by-text": "By text", 
"syn-func": "By Syntactic Function", 
"by-syn-func": "By Syntactic Function(tree)", 
"by-sem-feat": "By Semantic Feature", 
"by-pos": "By Part Of Speech" 
};
declare variable $lct:taxonomies := map {
    "by-concept": "tls-concepts-top",
    "by-diachronic": "tls-dates",
    "by-syn-func": "tls-syn-func"
};
declare function lct:citations-form($node as node()*, $model as map(*), $item as xs:string?, $perspective as xs:string?){
(
<div class="row">
 <div class="col-md-1"></div>
 {lrh:form-control-input(
   map{
    'id' : 'input-target'
    , 'col' : 'col-md-2'
    , 'value' : $item
    , 'label' : 'Item:'
    })}
 {lrh:form-control-select(map{
    'id' : 'select-perspective'
    , 'col' : 'col-md-3'
    , 'option-map' : $lct:perspectives
    , 'selected' : $perspective
    , 'label' : 'Perspectives:'
 })}
 <div class="col-md-3">
  <div class="row">
   <div class="col"><b>Grouping: Key 1</b> </div>
   <div class="col"><b>Key 2</b> </div>
 </div>
 <div class="row">
  {lrh:form-control-select(map{
    'id' : 'select-grouping-1'
    , 'col' : 'col'
    , 'option-map' : $lct:grouping
  })}
  {lrh:form-control-select(map{
    'id' : 'select-grouping-2'
    , 'col' : 'col'
    , 'selected' : 'none'
    , 'option-map' : map:put($lct:grouping, 'none', 'None')
 })}
 </div>
 </div>
 <div class="col-md-2">
 <b>　　</b><br/>
 <button type="button" class="btn btn-primary" onclick="do_citation()">Show</button>
 </div>
</div>,
<hr/>,
<div class="row" id="cit-results" aria-live="polite"/>,
<hr/>
)
};

(: Called by the citations API. :)
declare function lct:citations($map as map(*)){
    let $params := $map?parameters
    let $perspective := if ($params?perspective = "concepts") then "concept" else $params?perspective
    let $item := string($params?item)
    let $limit := xs:integer(($params?count[string(.) != ""], 10)[1])
    return
        if (normalize-space($item) = "") then lct:by-top($perspective, $limit)
        else
            let $set := switch ($perspective)
                case "chars" return
                    let $notes := $config:tls-data-root || "/notes"
                    return
                        (collection($notes || "/swl"), collection($notes || "/doc"))
                        //tei:orth[. = $item]/parent::tei:form/parent::tls:ann
                case "concept" return $config:tls-ann[@concept = $item or @concept-id = $item]
                case "syn-func" return $config:tls-ann[.//tls:syn-func[. = $item or @corresp = ("#" || $item, $item)]]
                case "users" return $config:tls-ann[tls:metadata/@resp = ("#" || $item, $item)]
                case "texts" return $config:tls-ann[tls:text/tls:srcline/@title = $item]
                default return ()
            let $group := $params?grouping
            let $secondary := ($params?group2[. != ""], "none")[1]
            let $groups := lct:group-citations($set, $group)
            let $total := count($set)
            return (
                <div class="col-md-2"><h3>Total: {$total}</h3></div>,
                <div class="col-md-10">{
                    if ($total = 0) then <p>No citations found.</p>
                    else lct:format-groups($groups, $group, $secondary, $total)
                }</div>
            )
};

declare function lct:group-citations($set, $group as xs:string) as map(*){
    map:merge(
        for $ann in $set
        for $key in lct:get-grouping-keys($ann, $group)
        group by $key
        return map:entry($key, $ann)
    )
};

declare function lct:get-grouping-keys($ann, $group as xs:string) as xs:string+ {
    let $keys := switch ($group)
        case "by-diachronic"
        case "diachronic" return lmd:get-metadata($ann, "tls-dates")[. != "notav"]
        case "texts"
        case "by-text" return $ann/tls:text/tls:srcline/@title
        case "syn-func" return $ann//tls:syn-func
        case "by-syn-func" return
            for $sf in $ann//tls:syn-func
            return (replace($sf/@corresp, "^#", "")[. != ""], string($sf))[1]
        case "by-sem-feat" return $ann//tls:sem-feat
        case "by-pos" return $ann//tei:pos
        case "chars"
        case "by-char" return ($ann/tei:form/tei:orth)[1]
        case "concept" return $ann/@concept
        case "by-concept" return ($ann/@concept-id[. != ""], $ann/@concept)[1]
        case "users" return replace($ann/tls:metadata/@resp, "^#", "")
        default return ()
    let $values := distinct-values($keys ! string(.))[. != ""]
    return if (exists($values)) then $values else ""
};

declare function lct:format-groups($groups, $group, $secondary, $total){
    let $taxonomy := $lct:taxonomies($group)
    return
        if ($taxonomy) then lct:format-tree($groups, $taxonomy, $group, $secondary, $total)
        else lct:format-result-map($groups, $group, $secondary, $total)
};

declare function lct:format-result-map($groups as map(*), $group, $secondary, $total){
    <div>{
        for $key in map:keys($groups)
        let $anns := $groups($key)
        let $count := count($anns)
        let $label := lct:format-key($key, $group, $anns[1])
        let $pct := format-number($count div $total * 100, "0.#")
        let $id := "res-map-" || util:uuid()
        order by $count descending, $label, $key
        return
            if ($group = "none") then lct:format-group($anns, $secondary)
            else
                <div>
                    <h3><button class="btn btn-link text-left" type="button" data-toggle="collapse"
                        data-target="#{$id}" aria-controls="{$id}" aria-expanded="false">{$label} ({$count} / {$pct}%)</button></h3>
                    <div id="{$id}" class="collapse container">
                        {lct:format-group($anns, $secondary)}
                        {if (lpm:can-use-linked-items()) then
                            <div class="float-right">Select items to apply these actions: {ltg:tag-actions(substring-after($id, "res-map-"))}</div>
                        else ()}
                    </div>
                </div>
    }</div>
};

declare function lct:format-group($anns, $secondary){
    if ($secondary = "none") then
        for $ann in $anns return lct:format-citation($ann, map{})
    else lct:format-groups(lct:group-citations($anns, $secondary), $secondary, "none", count($anns))
};

declare function lct:format-tree($groups, $taxonomy, $group, $secondary, $total){
    let $category := (collection($config:tls-data-root || "/core")//tei:category[@xml:id = $taxonomy])[1]
    (: Walk the taxonomy in memory to avoid a database lookup for each branch. :)
    let $root := document {$category}/tei:category
    let $keys := map:keys($groups)
    let $matched := $root/descendant-or-self::tei:category[@xml:id = $keys]
    let $active := ($matched | $matched/ancestor::tei:category)/@xml:id/string()
    let $tree := lct:tree-branch($root[@xml:id = $active], $groups, $active)
    let $remaining := map:remove($groups, $matched/@xml:id/string())
    return (
        if (exists($tree)) then <ul>{lct:format-tree-branch($tree, $secondary)}</ul> else (),
        if (map:size($remaining) gt 0) then lct:format-result-map($remaining, $group, $secondary, $total) else ()
    )
};

declare function lct:tree-branch($category as element(tei:category)?, $groups as map(*), $active as xs:string*) as map(*)? {
    let $direct := $groups(string($category/@xml:id))
    let $children := for $child in $category/tei:category[@xml:id = $active]
        return lct:tree-branch($child, $groups, $active)
    let $all := $direct | $children?all
    where exists($all)
    return map {
        "label": string($category/tei:catDesc),
        "direct": $direct,
        "all": $all,
        "children": $children
    }
};

declare function lct:format-tree-branch($branch as map(*), $secondary){
    let $id := "res-map-" || util:uuid()
    let $anns := $branch?direct
    let $count := count($branch?all)
    return
        <li>
            <button class="btn btn-link text-left" type="button" data-toggle="collapse"
                data-target="#{$id}" aria-controls="{$id}" aria-expanded="false">{$branch?label} ({$count})</button>
            <div id="{$id}" class="collapse">
                {if (exists($branch?children)) then
                    <ul>{
                        for $child in $branch?children
                        order by count($child?all) descending, $child?label
                        return lct:format-tree-branch($child, $secondary)
                    }</ul>
                else ()}
                {if ($anns) then lct:format-group($anns, $secondary) else ()}
            </div>
        </li>
};

declare function lct:format-key($key as xs:string, $group as xs:string, $ann){
    if ($key = "") then "Unclassified"
    else
        switch ($group)
            case "by-diachronic"
            case "diachronic" return (ltx:get-catdesc($key, "tls-dates", "desc")[. != ""], $key)[1]
            case "by-concept" return ($ann/@concept/string()[. != ""], $key)[1]
            case "by-syn-func" return
                ($ann//tls:syn-func[@corresp = ("#" || $key, $key)]/string()[. != ""], $key)[1]
            case "users" return tu:get-member-name($key)
            default return $key
};

declare function lct:by-top($perspective, $limit){
    let $entries := subsequence(
        for $ann in $config:tls-ann
        for $key in lct:get-grouping-keys($ann, $perspective)[. != ""]
        group by $key
        let $count := count($ann)
        order by $count descending, $key
        return array {$key, $count, $ann[1]},
        1, $limit
    )
    return
        <div class="col-md-10 offset-md-1"><ol>{
            for $entry in $entries
            let $label := lct:format-key($entry?1, $perspective, $entry?3)
            return
                <li><button class="btn btn-link" type="button" data-citation-perspective="{$perspective}"
                    data-citation-item="{$entry?1}" data-citation-label="{$label}">{$label} ({$entry?2})</button></li>
        }</ol></div>
};

declare function lct:format-citation($source as element(tls:ann), $options as map(*)){
(: Copy each row once for the field lookups used to render it. :)
let $node := document {$source}/tls:ann
, $creator-id := if ($node/tls:metadata/@resp) then substring($node/tls:metadata/@resp, 2) else ()
, $concept := data($node/@concept)
, $exemplum := if ($node/tls:metadata/@rating) then xs:int($node/tls:metadata/@rating) else 0
, $bg := if ($exemplum > 0) then "protypical-"||$exemplum else "bg-light"
, $marktext := if ($exemplum = 0) then "Mark this attribution as prototypical" else "Currently marked as prototypical "||$exemplum ||". Increase up to 3 then reset."
, $resp := tu:get-member-initials($creator-id)
, $zi := string-join($node/tei:form/tei:orth/text(), "/")
, $creation-date := format-dateTime($node/tls:metadata/@created, "[Y0001]-[M01]-[D01]/[H01]:[m01]:[s01]")
, $src := data($node/tls:text/tls:srcline/@title)
, $line := string-join($node/tls:text/tls:srcline/text(), '') => normalize-space()
, $type := $source/ancestor::tei:TEI/@type
, $target := substring(data($node/tls:text/tls:srcline/@target), 2)
, $loc := try {xs:int((tokenize($target, "_")[3] => tokenize("-"))[1])} catch * {0}
, $tr := string-join($node/tls:text/tls:line/text(), '') => normalize-space()
, $pr := string-join($node/tei:form/tei:pron, '/')
, $sf := $node//tls:syn-func/text()
, $sm := $node//tls:sem-feat/text()
, $def := $node//tei:def/text()
, $attid := $node/@xml:id/string()
return
<div class="row {$bg}">
<div class="col-sm-1" title="{$creation-date}"><span class="chn-font">{$zi}</span> ({$pr}){lct:set-value('chars', ($node/tei:form/tei:orth)[1])}</div>
<div class="col-sm-1"><a href="concept.html?concept={encode-for-uri($concept)}{$node/tei:sense/@corresp}">{$concept}</a> {lct:set-value('concept', $concept)}</div>
<div class="col-sm-4"><a href="textview.html?location={$target}{if ($type='remote')then '&amp;mode=remote'else()}" class="font-weight-bold">{$src, $loc}</a>&#160;{$line}{if (1) then (<br/>,
   <button class="btn small" type="button" title="More translations" data-line="{$line}" data-segment-id="{$target}" data-citation-translation="{$attid}">
<img class="icon"  src="resources/icons/octicons/svg/info.svg"/></button>,
<span id="{$attid}-tr">{$tr}</span>
) else ()}</div>
<div class="col-sm-2"><span class="font-weight-bold ml-2">{$sf}</span> {if ($sm) then ("&#160;",<em>{$sm}</em>) else ()} {lct:set-value('syn-func', ($sf)[1])}</div>
<div class="col-sm-3">{$def}
  {lrh:swl-buttons(map{'ann': 'swl', 'resp': $resp, 'user' : sm:id()//sm:real/sm:username/text(), 'creator-id': $creator-id, 'node': $node, 'zi': $zi, 'context' : 'cit', 'marktext' : $marktext})}
  <span><br/>{"{"|| $creator-id ||"}　", $creation-date}</span>
</div>
<div class="col-sm-1" title="tags">{ if (lpm:can-use-linked-items()) then <input class="form-check-input" type="checkbox" name="res-check" value="" id="res-{$attid}"/> else ()}{ltg:show-tags($node, map{})}</div>
</div>
};

declare function lct:set-value($perspective, $item){
    if (string($item) != "") then
        <button class="btn badge badge-light" type="button" data-citation-perspective="{$perspective}"
            data-citation-item="{$item}" title="Set the item and perspective to this value">CIT</button>
    else ()
};

declare function lct:cit-count($node as node()*, $model as map(*)){
    count($config:tls-ann)
};
