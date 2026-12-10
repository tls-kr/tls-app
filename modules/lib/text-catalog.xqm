xquery version "3.1";

module namespace cat="http://hxwd.org/lib/text-catalog";

import module namespace config="http://hxwd.org/config" at "../config.xqm";
import module namespace pass="http://hxwd.org/lib/passages" at "passages.xqm";

declare namespace tei="http://www.tei-c.org/ns/1.0";
declare namespace sm="http://exist-db.org/xquery/securitymanager";
declare namespace ucd="http://www.unicode.org/ns/2003/ucd/1.0";

declare variable $cat:shortcut-copy-limit := 8 * 1024 * 1024;

declare function cat:guest-mode($path as xs:string, $right as xs:string) as xs:boolean {
    try {
        let $permission := sm:get-permissions(xs:anyURI($path))/sm:permission
        let $ace := ($permission/sm:acl/sm:ace[@who = "guest"][contains(@mode, $right)])[1]
        let $offset := if ($permission/@owner = "guest") then 0
                       else if ($permission/@group = "guest") then 3 else 6
        return
            if ($ace) then $ace/@access_type = "ALLOWED"
            else contains(substring($permission/@mode, $offset + 1, 3), $right)
    } catch * { false() }
};

declare function cat:public($text as element(tei:TEI)) as xs:boolean {
    let $identity := sm:id()
    return if (($identity//sm:effective/sm:username, $identity//sm:real/sm:username)[1] = "guest") then true()
    else
        let $path := document-uri(root($text))
        let $parts := tokenize($path, "/")
        return cat:guest-mode($path, "r") and
            (every $i in 2 to (count($parts) - 1) satisfies
                cat:guest-mode(string-join(subsequence($parts, 1, $i), "/"), "x"))
};

declare function cat:preferred($texts as element(tei:TEI)*) as element(tei:TEI)? {
    (for $text in $texts
     let $path := document-uri(root($text))
     let $branch := tokenize(substring-after($path, $config:tls-texts-root || "/"), "/")[1]
     order by (index-of(("tls", "KR", "nocat"), $branch), 4)[1], $path
     return $text)[1]
};

declare function cat:all() as element(tei:TEI)* {
    for $text in collection($config:tls-texts-root)/tei:TEI[@xml:id][tei:text/tei:body]
    where cat:public($text)
    group by $id := string($text/@xml:id)
    order by $id collation "http://www.w3.org/2005/xpath-functions/collation/codepoint"
    return cat:preferred($text)
};

declare function cat:get($id as xs:string) as element(tei:TEI)? {
    cat:preferred(collection($config:tls-texts-root)/tei:TEI[@xml:id = $id][tei:text/tei:body][cat:public(.)])
};

declare function cat:titles($text as element(tei:TEI)) as element(tei:title)* {
    $text/tei:teiHeader/tei:fileDesc/tei:titleStmt/tei:title
};

declare function cat:title($text as element(tei:TEI)) as xs:string {
    normalize-space(string((cat:titles($text)[@type = "main"],
        cat:titles($text)[not(@subtype = "tls-shortcut")], $text/@xml:id)[1]))
};

declare function cat:handles($text as element(tei:TEI)) as element(tei:title)* {
    cat:titles($text)[@type = "short"][@subtype = "tls-shortcut"]
};

declare function cat:reader-link($location as xs:string) as xs:string {
    "textview.html?location=" || encode-for-uri($location) || "&amp;prec=0"
};

declare function cat:key($input as xs:string?) as xs:string {
    upper-case(normalize-space($input))
};

declare function cat:han($title as xs:string) as xs:integer* {
    string-to-codepoints($title)[
        (. ge 13312 and . le 19903) or (. ge 19968 and . le 40959) or
        (. ge 63744 and . le 64255) or (. ge 131072 and . le 205743)
    ]
};

declare function cat:hex($point as xs:integer) as xs:string {
    let $digit := substring("0123456789ABCDEF", ($point mod 16) + 1, 1)
    return if ($point lt 16) then $digit else cat:hex($point idiv 16) || $digit
};

(: Start with the indexed title QName across the corpus. Starting at TEI
 : roots makes eXist join every intermediate header element before filtering. :)
declare function cat:works-for-titles($titles as element(tei:title)*) as element(tei:TEI)* {
    $titles/parent::tei:titleStmt/parent::tei:fileDesc/parent::tei:teiHeader/parent::tei:TEI
};

declare function cat:generated($key as xs:string) as element(tei:TEI)* {
    let $path := $config:tls-data-root || "/guangyun/ucd.unihan.flat.xml"
    where matches($key, "^[A-Z]+$") and doc-available($path)
    let $length := string-length($key)
    let $candidates :=
        for $title in collection($config:tls-texts-root)//tei:title[not(@subtype = "tls-shortcut")]
        let $han := cat:han(string($title))
        where count($han) = $length
        return map {"title": $title, "points": $han ! cat:hex(.)}
    let $points := distinct-values($candidates?points)
    let $readings := map:merge(
        for $char in doc($path)//ucd:char[@cp = $points][@kMandarin != ""]
        let $initial := upper-case(substring(normalize-unicode($char/@kMandarin, "NFD"), 1, 1))
        where matches($initial, "^[A-Z]$")
        return map:entry(string($char/@cp), $initial)
    )
    let $titles :=
        for $candidate in $candidates
        where string-join($candidate?points ! $readings(.)) = $key
        return $candidate?title
    let $works := cat:works-for-titles($titles)
    return
        for $id in distinct-values($works/@xml:id)
        let $text := cat:get($id)
        where exists($text intersect $works)
        order by $id
        return $text
};

declare function cat:aliases($key as xs:string) as element(tei:TEI)* {
    let $handles := collection($config:tls-texts-root)//tei:title[@type = "short"][@subtype = "tls-shortcut"]
    let $handle-ids := distinct-values(cat:works-for-titles($handles[cat:key(.) = $key])/@xml:id)
    let $explicit :=
        for $id in $handle-ids
        let $text := cat:get($id)
        where exists($text) and exists(cat:handles($text)[cat:key(.) = $key])
        order by $id
        return $text
    let $path := $config:tls-texts-meta || "/textdates.xml"
    return
        if ($explicit) then $explicit
        else
            let $legacy :=
                if (doc-available($path)) then
                    for $row in doc($path)/*/data[cat:key(@tls) = $key]
                    let $id := replace($row/@corresp, "^#", "")
                    return
                        if ($id = ("", "None")) then
                            let $title := normalize-space($row/@title)
                            let $titles := collection($config:tls-texts-root)//tei:title[normalize-space(.) = $title]
                            let $ids := distinct-values(cat:works-for-titles($titles)/@xml:id)
                            let $texts :=
                                for $match in $ids
                                let $text := cat:get($match)
                                where exists($text) and exists(cat:titles($text)[normalize-space(.) = $title])
                                return $text
                            return $texts[count($texts) = 1]
                        else cat:get($id)
                else ()
            return if ($legacy) then $legacy/. else cat:generated($key)
};

declare function cat:shortcut($query as xs:string?) as map(*)? {
    let $query := normalize-space($query)
    let $parts := analyze-string($query,
        "^([A-Za-z]+([. ][A-Za-z]+)*) ([1-9][0-9]*(\.[1-9][0-9]*)?)$")/*:match
    let $alias := if ($parts) then string($parts/*:group[@nr = "1"])
                  else if (matches($query, "^[A-Z]+([. ][A-Z]+)*$")) then $query else ()
    return
        if (empty($alias)) then ()
        else
            let $ref := string($parts/*:group[@nr = "3"])
            let $texts := cat:aliases(cat:key($alias))
            let $matches :=
                for $text in $texts
                let $id := string($text/@xml:id)
                let $units :=
                    if (not($ref)) then ()
                    else
                        let $path := document-uri(root($text))
                        let $size := xmldb:size(replace($path, "/[^/]+$", ""), tokenize($path, "/")[last()])
                        (: Use a bounded in-memory copy to avoid persistent QName scans. :)
                        let $source := if ($size gt 0 and $size le $cat:shortcut-copy-limit)
                                       then document { $text }/tei:TEI else $text
                        return pass:resolve(pass:tree($source), $ref)
                let $title := cat:title($text)
                return
                    if (exists($units[?anchor])) then
                        for $unit in $units[?anchor]
                        return map {"id": $id, "title": $title, "location": $unit?anchor, "passage": $unit?title}
                    else map {"id": $id, "title": $title, "location": if ($ref) then () else $id}
            return
                if (empty($matches)) then ()
                else map {"matches": array {$matches}, "ref": $ref}
};
