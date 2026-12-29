///|
fn make_order_desc() -> @reflect.MessageDescriptor {
  let id_field : @reflect.FieldDescriptor = {
    name: "id",
    full_name: "orders.Order.id",
    number: 1,
    kind: String,
    cardinality: Optional,
    json_name: "id",
    text_name: "id",
    has_presence: false,
    is_extension: false,
    is_map: false,
    packed: false,
    oneof_index: None,
    message_type: None,
    enum_type: None,
    has_default: false,
    default_value: Invalid,
    default_enum_name: None,
    containing_message: "orders.Order",
    map_key_field: None,
    map_value_field: None,
  }
  {
    name: "Order",
    full_name: "orders.Order",
    syntax: Proto3,
    fields: [id_field],
    oneofs: [],
    is_map_entry: false,
    reserved_names: [],
    reserved_ranges: [],
    required_numbers: [],
    extension_ranges: [],
    nested_messages: [],
    nested_enums: [],
    nested_extensions: [],
    file_path: "orders.proto",
    map_key: None,
    map_value: None,
  }
}

///|
test "gateway transcodes HTTP path variable to protobuf unary RPC and back" {
  let desc = make_order_desc()
  let server = @zrpc.RpcServer::new(
    @conf.RpcServerConf::new(name="orders", port=0),
  )
  let method_desc : @moonrpc.Method = {
    service: "orders.OrderService",
    name: "GetOrder",
  }
  server.register(method_desc, req_bytes => {
    let msg = @dynamic.Message::new(desc)
    @proto.decode(req_bytes, msg) catch {
      _ => return b""
    }
    let id = msg.get(desc.fields[0]).string()
    let reply = @dynamic.Message::new(desc)
    reply.set(desc.fields[0], String("order:" + id))
    @proto.encode(reply) catch {
      _ => b""
    }
  })
  let ch = @zrpc.RpcChannel::connect(server)
  let gw = Gateway::new(ch)
  gw.add_rule({
    http_method: "GET",
    pattern: "/v1/orders/{id}",
    grpc_path: "/orders.OrderService/GetOrder",
    input_desc: desc,
    output_desc: desc,
    body_field: None,
  })
  let resp = gw.handle("GET", "/v1/orders/42", "")
  assert_eq(resp.status, 200)
  let text = @utf8.decode(resp.body)
  assert_true(text.contains("order:42"))
  // Unmatched path returns RFC 9457 404.
  let miss = gw.handle("GET", "/v1/unknown", "")
  assert_eq(miss.status, 404)
}
