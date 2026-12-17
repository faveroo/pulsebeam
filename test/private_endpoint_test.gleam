import pulsebeam/private_endpoint

pub fn configured_exact_https_dns_test() {
  let hosts = [" STATUS.Example.COM "]
  assert private_endpoint.allowed("https://status.example.com/health", hosts)
  assert private_endpoint.allowed(
    "https://status.example.com:443/health",
    hosts,
  )
  assert !private_endpoint.allowed("https://status.example.com", [])
  assert !private_endpoint.allowed("https://api.status.example.com/", hosts)
  assert !private_endpoint.allowed("https://status.example.com/", [
    "*.example.com",
  ])
}

pub fn credentials_and_untrusted_locators_are_rejected_test() {
  let hosts = ["status.example.com", "127.0.0.1", "localhost"]
  assert !private_endpoint.allowed("http://status.example.com/", hosts)
  assert !private_endpoint.allowed("https://status.example.com:80/", hosts)
  assert !private_endpoint.allowed(
    "https://status.example.com@other.example.com/",
    hosts,
  )
  assert !private_endpoint.allowed(
    "https://status.example.com@status.example.com/",
    hosts,
  )
  assert !private_endpoint.allowed(
    "https://status.example.com/health?token=123",
    hosts,
  )
  assert !private_endpoint.allowed(
    "https://status.example.com/health#hidden",
    hosts,
  )
  assert !private_endpoint.allowed("https://status.example.com/health\n", hosts)
  assert !private_endpoint.allowed("https://127.0.0.1/", hosts)
  assert !private_endpoint.allowed("https://localhost/", hosts)
}

pub fn post_requires_both_exact_operator_lists_test() {
  let url = "https://status.example.com/health"
  let approved = ["status.example.com"]
  assert !private_endpoint.post_allowed(url, approved, [])
  assert !private_endpoint.post_allowed(url, [], approved)
  assert !private_endpoint.post_allowed(url, approved, ["*.example.com"])
  assert private_endpoint.post_allowed(url, approved, [" STATUS.EXAMPLE.COM "])
  assert !private_endpoint.post_allowed(
    "http://status.example.com/health",
    approved,
    approved,
  )
}
