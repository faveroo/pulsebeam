import gleam/list
import pulsebeam/infrastructure/http/egress
import pulsebeam/service

pub fn public_and_mixed_dns_answers_test() {
  assert egress.validate_addresses(["8.8.8.8", "2606:4700:4700::1111"], "")
    == Ok("8.8.8.8")
  assert egress.validate_addresses(["8.8.8.8", "10.1.2.3"], "") == Error(Nil)
  assert egress.validate_addresses([], "") == Error(Nil)
  assert egress.validate_addresses(["8.8.8.8", "not-an-ip"], "") == Error(Nil)
  assert egress.validate_addresses(["127.1"], "") == Error(Nil)
  assert egress.validate_addresses(["0x7f000001"], "") == Error(Nil)
  assert egress.validate_addresses(["999.0.0.1"], "") == Error(Nil)
}

pub fn special_addresses_are_denied_test() {
  [
    "0.0.0.0", "127.0.0.1", "169.254.169.254", "100.64.0.1", "10.0.0.1",
    "172.16.0.1", "192.168.0.1", "192.0.2.1", "198.18.1.1", "224.0.0.1",
    "255.255.255.255", "::", "::1", "::ffff:127.0.0.1", "::ffff:8.8.8.8",
    "fe80::1", "fc00::1", "ff02::1", "64:ff9b::808:808", "2001:db8::1",
    "2002::1", "168.63.129.16",
  ]
  |> list.each(fn(address) {
    assert egress.validate_addresses([address], "") == Error(Nil)
  })
}

pub fn explicitly_opted_in_private_cidrs_test() {
  let cidrs = "10.23.0.0/16, fd12:3456::/32"
  assert egress.validate_addresses(["10.23.3.4", "fd12:3456::a"], cidrs)
    == Ok("10.23.3.4")
  assert egress.validate_addresses(["10.24.0.1"], cidrs) == Error(Nil)
  assert egress.validate_addresses(["169.254.169.254"], cidrs) == Error(Nil)
  assert egress.validate_addresses(["fd00:ec2::254"], "fc00::/7") == Error(Nil)
  assert egress.validate_addresses(["fd20:ce::254"], "fc00::/7") == Error(Nil)
  assert egress.validate_addresses(["8.8.8.8"], "0.0.0.0/0") == Error(Nil)
  assert egress.validate_addresses(["8.8.8.8"], "169.254.0.0/16") == Error(Nil)
  assert egress.validate_addresses(["8.8.8.8"], "10.0.0.1/8") == Error(Nil)
  assert egress.validate_addresses(["8.8.8.8"], "10.0.0.0/8,") == Error(Nil)
}

pub fn provenance_survives_request_and_state_changes_test() {
  let assert Ok(config) =
    service.new("fixture", "https://fixture.invalid", 200, 60, service.Private)
  assert !service.is_managed(config)
  let managed = service.with_managed(config, True)
  let assert Ok(changed) =
    service.with_request(
      managed,
      service.RequestConfig("HEAD", "", "", "", "contains"),
    )
  assert service.is_managed(service.enable(service.disable(changed)))
}
