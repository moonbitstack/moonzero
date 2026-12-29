///|
/// go-zero's canonical form for a config key (← the `WithCanonicalKeyFunc` that
/// `conf.Load` installs): lowercased, with `_` and `-` dropped. Every lookup
/// compares on this form, so `MaxBytes`, `maxBytes`, `max_bytes` and `max-bytes`
/// all name one field — which is what lets a genuine go-zero `etc/*.yaml`, whose
/// keys are all PascalCase, load into a config instead of silently yielding
/// defaults.
pub fn canonical_key(key : String) -> String {
  let low = key.to_lower()
  let sb = StringBuilder()
  for i = 0; i < low.length(); i = i + 1 {
    let c = low[i].to_int()
    if c != '_'.to_int() && c != '-'.to_int() {
      sb.write_char(low[i].unsafe_to_char())
    }
  }
  sb.to_string()
}

///|
/// A loaded config document (← go-zero's `conf.Load`): a parsed mapping read
/// through canonical keys and dotted paths, with the `,env=NAME` override and the
/// `default=` / `options=` / `range=` constraints go-zero spells as struct tags.
///
/// A field that is absent and has no default is an error, and so is a value that
/// violates its `options=` or `range=` constraint — a bad value never degrades
/// into the default.
pub struct Conf {
  root : Map[String, Json]
}

///|
/// Load a document from JSON. Raises `Refused` on malformed JSON or a
/// non-object root.
///
/// With `vars`, `${NAME}` and `$NAME` in the text are replaced first (← go-zero's
/// `conf.UseEnv()`); `knobs` says what an unset name becomes, an empty string by
/// default as with Go's `os.ExpandEnv`.
pub fn Conf::of_json(
  src : String,
  vars? : @expand.Vars,
  knobs? : @expand.Knobs,
) -> Conf raise Refused {
  read(src, vars, knobs, "JSON", text => @moonconf.of_json(text))
}

///|
/// Load a document from the YAML go-zero ships as `etc/*.yaml`. Raises
/// `Refused` on malformed YAML or a non-mapping root. `vars` and `knobs` are as
/// for `of_json`.
pub fn Conf::of_yaml(
  src : String,
  vars? : @expand.Vars,
  knobs? : @expand.Knobs,
) -> Conf raise Refused {
  read(src, vars, knobs, "YAML", text => @moonconf.of_yaml(text))
}

///|
/// Load a document from TOML, the third format go-zero's `conf.Load` reads.
/// Raises `Refused` on malformed TOML. `vars` and `knobs` are as for `of_json`.
pub fn Conf::of_toml(
  src : String,
  vars? : @expand.Vars,
  knobs? : @expand.Knobs,
) -> Conf raise Refused {
  read(src, vars, knobs, "TOML", text => @moonconf.of_toml(text))
}

///|
/// Expand, read with moonconf, and keep the root mapping.
fn read(
  src : String,
  vars : @expand.Vars?,
  knobs : @expand.Knobs?,
  format : String,
  parse : (StringView) -> @moonconf.Node raise @moonconf.Refused,
) -> Conf raise Refused {
  let text = match vars {
    Some(vars) =>
      @expand.expand(src, vars, knobs=knobs.unwrap_or(@expand.lenient)) catch {
        err => raise Refused("cannot expand the \{format}: \{err}")
      }
    None => src
  }
  let node = parse(text) catch {
    err => raise Refused("invalid \{format}: \{err}")
  }
  match @moonconf.native(node) {
    Object(m) => { root: m, }
    _ => raise Refused("config root must be a \{format} mapping")
  }
}

///|
/// Split a dotted path into its segments. A key containing a literal `.` is
/// therefore unreachable; go-zero's own nested lookups have the same shape.
fn path_segments(path : String) -> Array[String] {
  let out : Array[String] = []
  let sb = StringBuilder()
  for i = 0; i < path.length(); i = i + 1 {
    if path[i].to_int() == '.'.to_int() {
      out.push(sb.to_string())
      sb.reset()
    } else {
      sb.write_char(path[i].unsafe_to_char())
    }
  }
  out.push(sb.to_string())
  out
}

///|
/// The entry of `obj` whose key matches `seg` canonically.
fn entry_of(obj : Map[String, Json], seg : String) -> Json? {
  let want = canonical_key(seg)
  for k, v in obj {
    if canonical_key(k) == want {
      return Some(v)
    }
  }
  None
}

///|
/// The value at a dotted `path`, or `None` if any segment is missing or a
/// non-mapping is walked into.
pub fn Conf::at(self : Conf, path : String) -> Json? {
  let mut cur = Json::object(self.root)
  for seg in path_segments(path) {
    match cur {
      Object(m) =>
        match entry_of(m, seg) {
          Some(v) => cur = v
          None => return None
        }
      _ => return None
    }
  }
  Some(cur)
}

///|
/// The value at `path`, treating an explicit `null` as absent so `Host:` with no
/// value falls back to its default the way an omitted key does.
fn Conf::present(self : Conf, path : String) -> Json? {
  match self.at(path) {
    Some(Null) => None
    other => other
  }
}

///|
/// The raw value backing a field: a non-empty `env` variable first (go-zero's
/// `,env=`), then the path, then each alternative spelling in turn.
fn Conf::raw(
  self : Conf,
  path : String,
  also : Array[String],
  env : String?,
) -> Json? {
  match env {
    Some(name) =>
      match @env.get_env_var(name) {
        // go-zero ignores an env var that is set but empty
        Some(v) => if v.length() > 0 { return Some(Json::string(v)) }
        None => ()
      }
    None => ()
  }
  match self.present(path) {
    Some(v) => return Some(v)
    None => ()
  }
  for a in also {
    match self.present(a) {
      Some(v) => return Some(v)
      None => ()
    }
  }
  None
}
