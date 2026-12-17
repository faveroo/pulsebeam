# Product Vision

## Problem

Digital services, APIs, and critical endpoints are used daily by people and organizations, and their unavailability or degradation can directly affect applications and processes that depend on them.

There is not always a centralized, easy-to-understand source that allows users to follow service availability, analyze operating history, identify changes in response time, and compare automated monitoring with reports from other users.

PulseBeam aims to address this problem through a centralized monitoring platform capable of continuously tracking services and endpoints, preserving their operational history, and providing indicators that make current status and long-term reliability easier to understand.

## Product vision

PulseBeam is a self-hosted monitoring platform for the availability and health of digital services. Each operator runs and controls their own instance and data.

### My PulseBeam

The core experience: authenticated users monitor their own endpoints and systems with private check history, metrics, incidents and alerts. Other accounts cannot see their monitors.

### Shared Status (optional)

Operators may enable a separate shared Status page for administrator-published services. Viewers who can reach the installation can see approved status, uptime, latency, historical charts and Health Scores. Optional comments and failure reports stay disabled by default. There is no centralized hosted catalog.

Both experiences share the same Monitoring Engine and PostgreSQL database. See [self-hosting](self-hosting.md).

## General objective

Develop a self-hosted platform using Gleam and the BEAM ecosystem to continuously monitor the availability and performance of digital services, APIs, and endpoints, allowing users to follow operational history, health indicators, and community-reported incidents.

## Specific objectives

- Periodically monitor registered services and endpoints.
- Record HTTP response codes and response times.
- Maintain a history of checks.
- Present availability and performance through charts and metrics.
- Calculate availability over relevant periods.
- Define a Health Score between 0 and 100 based on objective monitoring data.
- Allow authenticated users to maintain private endpoints in My PulseBeam.
- Allow operators to maintain an optional curated shared Status catalog.
- Allow users to favorite public services and receive alerts about incidents.
- Allow authenticated users to report possible failures and comment on public services.
- Keep automated monitoring separate from community perception.

## In scope for v1.0

- HTTP service monitoring.
- Concurrent checks.
- Scheduling.
- Check history.
- Uptime and latency metrics.
- Health Score.
- Web/API access to monitoring data.
- Authentication.
- Private user endpoints.
- Optional shared Status services.
- Favorites and incident notifications.
- Optional reports and comments on shared services.
- Basic administration and moderation.

## Out of scope for v1.0

- Vulnerability scanning.
- CVE detection.
- Penetration testing.
- Exploit detection.
- Advanced TLS/security auditing.
- Infrastructure agents.
- CPU/RAM monitoring.
- Mobile applications.
- Advanced synthetic browser monitoring.

Security and vulnerability monitoring may be evaluated in a future major phase after the availability-monitoring product is stable.
