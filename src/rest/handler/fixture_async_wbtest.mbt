///|
/// Drive an app with one empty request and collect the events it sends, so a
/// middleware's decision is visible as the wire events it produced.
async fn run_app(
  app : @moonasgi.AsgiApp,
  scope : @moonasgi.Scope,
) -> Array[@moonasgi.Event] {
  let events : Array[@moonasgi.Event] = []
  let sent : Ref[Bool] = { val: false, }
  let receive : @moonasgi.Receive = () => {
    if sent.val {
      @moonasgi.Event::HttpDisconnect
    } else {
      sent.val = true
      @moonasgi.Event::HttpRequest(body=b"", more_body=false)
    }
  }
  app(scope, receive, event => events.push(event))
  events
}
