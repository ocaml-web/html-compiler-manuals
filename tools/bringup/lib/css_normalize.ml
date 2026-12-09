open Soup

type rule = { name : string; declarations : (string * string) list }

let trim = String.trim

let declarations css =
  String.split_on_char ';' css
  |> List.filter_map (fun declaration ->
      match String.split_on_char ':' declaration with
      | [key; value] -> Some (String.lowercase_ascii (trim key), String.lowercase_ascii (trim value))
      | _ -> None)

let parse_css css =
  let regex = Str.regexp "\\.c\\([0-9]+\\)[ \t\r\n]*{\\([^}]*\\)}" in
  let rec scan offset rules =
    try
      let _ = Str.search_forward regex css offset in
      let finish = Str.match_end () in
      let name = "c" ^ Str.matched_group 1 css in
      let props = Str.matched_group 2 css |> declarations in
      scan finish ({ name; declarations = props } :: rules)
    with Not_found -> List.rev rules
  in
  scan 0 []

(* Hevea rules whose declarations are exactly one of these sets get the
   matching semantic classes, which the reference stylesheet and
   [Assets.compatibility_css] define. *)
let semantic_rules = [
  ["font-family", "monospace"; "color", "blue"], ["syntax-token"];
  ["font-style", "italic"; "color", "maroon"], ["nonterminal"];
  ["font-family", "monospace"; "font-weight", "bold"], ["font-bold"; "font-tt"];
  ["font-family", "monospace"; "font-style", "italic"], ["font-tt"; "font-it"];
  ["font-family", "monospace"], ["font-tt"];
  ["font-style", "italic"; "font-weight", "bold"], ["font-bold"; "font-it"];
  ["font-style", "italic"], ["font-it"];
  ["font-style", "oblique"], ["font-sl"];
  ["font-weight", "bold"], ["font-bold"];
  ["font-family", "sans-serif"], ["osvariant"];
  ["color", "blue"], ["legacy-blue"];
]

let hevea_prefix = "hevea-"

(* Every other rule keeps its own declarations under a class derived from its
   name, so that no two Hevea rules ever share a class. *)
let semantic_classes rule =
  let declarations = List.sort_uniq compare rule.declarations in
  match List.find_opt (fun (set, _) -> List.sort compare set = declarations) semantic_rules with
  | Some (_, classes) -> classes
  | None -> [hevea_prefix ^ rule.name]

let compatibility_css css =
  parse_css css
  |> List.filter_map (fun rule ->
      match semantic_classes rule with
      | [name] when String.starts_with ~prefix:hevea_prefix name ->
          let declarations = rule.declarations
            |> List.map (fun (key, value) -> key ^ ": " ^ value ^ ";")
            |> String.concat " " in
          Some ("." ^ name ^ " { " ^ declarations ^ " }\n")
      | _ -> None)
  |> String.concat ""

let replace_class node old_class new_classes =
  let classes = Soup.classes node |> List.filter (( <> ) old_class) in
  let combined = List.fold_left (fun current name -> if List.mem name current then current else current @ [name]) classes new_classes in
  Soup.set_attribute "class" (String.concat " " combined) node

let normalize_classes rules soup =
  let by_name = List.map (fun rule -> rule.name, rule) rules in
  soup $$ "*[class]" |> to_list |> List.iter (fun node ->
      List.iter (fun old_class ->
          match List.assoc_opt old_class by_name with
          | None -> ()
          | Some rule -> replace_class node old_class (semantic_classes rule))
        (Soup.classes node))

let normalize_legacy soup =
  soup $$ "font" |> to_list |> List.iter (fun node ->
      let color = Soup.attribute "color" node |> Option.value ~default:"" |> String.lowercase_ascii in
      Soup.delete_attribute "color" node;
      Soup.set_name "span" node;
      (match color with
       | "blue" -> Soup.add_class "syntax-token" node
       | "maroon" -> Soup.add_class "nonterminal" node
       | _ -> ()));
  ["tt", "font-tt"; "i", "font-it"; "b", "font-bold"]
  |> List.iter (fun (tag, class_name) ->
      soup $$ tag |> to_list |> List.iter (fun node ->
          Soup.set_name "span" node;
          Soup.add_class class_name node));
  soup $$ "center" |> to_list |> List.iter (fun node ->
      Soup.set_name "div" node;
      Soup.add_class "center" node)
