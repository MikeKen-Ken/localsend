use std::net::{IpAddr, Ipv4Addr};
use std::str::FromStr;

pub(crate) fn normalize_ip(ip: IpAddr) -> IpAddr {
    match ip {
        IpAddr::V4(v4) => IpAddr::V4(v4),
        IpAddr::V6(v6) => match v6.segments() {
            [0, 0, 0, 0, 0, 0xffff, hi, lo] => IpAddr::V4(Ipv4Addr::new(
                (hi >> 8) as u8,
                hi as u8,
                (lo >> 8) as u8,
                lo as u8,
            )),
            _ => IpAddr::V6(v6),
        },
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub(crate) enum IpCidr {
    V4 { network: u32, mask: u32 },
    V6 { network: u128, mask: u128 },
}

impl IpCidr {
    pub(crate) fn parse(raw: &str) -> Option<Self> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return None;
        }

        let (ip_str, prefix_str) = match trimmed.split_once('/') {
            Some((ip_part, prefix_part)) => (ip_part.trim(), Some(prefix_part.trim())),
            None => (trimmed, None),
        };

        let ip = normalize_ip(IpAddr::from_str(ip_str).ok()?);
        match ip {
            IpAddr::V4(v4) => {
                let prefix = match prefix_str {
                    Some(p) => p.parse::<u32>().ok()?,
                    None => 32,
                };
                if prefix > 32 {
                    return None;
                }
                let mask = if prefix == 0 {
                    0
                } else {
                    u32::MAX << (32 - prefix)
                };
                let network = u32::from(v4) & mask;
                Some(Self::V4 { network, mask })
            }
            IpAddr::V6(v6) => {
                let prefix = match prefix_str {
                    Some(p) => p.parse::<u32>().ok()?,
                    None => 128,
                };
                if prefix > 128 {
                    return None;
                }
                let mask = if prefix == 0 {
                    0
                } else {
                    u128::MAX << (128 - prefix)
                };
                let network = u128::from(v6) & mask;
                Some(Self::V6 { network, mask })
            }
        }
    }

    pub(crate) fn contains(&self, ip: IpAddr) -> bool {
        match (*self, normalize_ip(ip)) {
            (Self::V4 { network, mask }, IpAddr::V4(v4)) => (u32::from(v4) & mask) == network,
            (Self::V6 { network, mask }, IpAddr::V6(v6)) => (u128::from(v6) & mask) == network,
            _ => false,
        }
    }
}

pub(crate) fn parse_trusted_proxies(raw: &str) -> Vec<IpCidr> {
    let mut cidrs = Vec::new();
    for entry in raw.split(',') {
        let trimmed = entry.trim();
        if trimmed.is_empty() {
            continue;
        }
        match IpCidr::parse(trimmed) {
            Some(cidr) => cidrs.push(cidr),
            None => tracing::warn!("Ignoring invalid TRUSTED_PROXIES entry: {trimmed}"),
        }
    }
    cidrs
}

pub(crate) fn resolve_client_ip(
    remote_ip: IpAddr,
    x_forwarded_for: Option<&str>,
    trusted_proxies: &[IpCidr],
) -> IpAddr {
    let remote = normalize_ip(remote_ip);
    if trusted_proxies.is_empty() || !trusted_proxies.iter().any(|c| c.contains(remote)) {
        return remote;
    }

    let Some(header) = x_forwarded_for else {
        return remote;
    };

    for segment in header.split(',').rev() {
        let trimmed = segment.trim();
        if trimmed.is_empty() {
            return remote;
        }
        let Ok(parsed) = IpAddr::from_str(trimmed) else {
            return remote;
        };
        let normalized = normalize_ip(parsed);
        if !trusted_proxies.iter().any(|c| c.contains(normalized)) {
            return normalized;
        }
    }

    remote
}

pub(crate) fn get_ip_group(ip: IpAddr) -> String {
    match ip {
        IpAddr::V4(ip) => {
            // IPv4: Each IP address is already a group.
            ip.to_string()
        }
        IpAddr::V6(ip) => {
            // IPv6: We treat /64 as a group.
            let segments = ip.segments();
            format!(
                "{:x}:{:x}:{:x}:{:x}",
                segments[0], segments[1], segments[2], segments[3]
            )
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_get_ip_group() {
        assert_eq!(
            get_ip_group(IpAddr::from_str("1.2.3.4").unwrap()),
            "1.2.3.4"
        );
        assert_eq!(
            get_ip_group(IpAddr::from_str("1:2:3:4:5:6:7:8").unwrap()),
            "1:2:3:4"
        );
        assert_eq!(
            get_ip_group(IpAddr::from_str("a:b:c:d:e:f:0:1").unwrap()),
            "a:b:c:d"
        );
    }

    #[test]
    fn test_resolve_client_ip_ignores_xff_without_trusted_proxies() {
        let remote = IpAddr::from_str("203.0.113.10").unwrap();
        assert_eq!(
            resolve_client_ip(remote, Some("1.2.3.4, 5.6.7.8"), &[]),
            remote
        );
    }

    #[test]
    fn test_resolve_client_ip_ignores_xff_from_untrusted_remote() {
        let trusted = parse_trusted_proxies("10.0.0.0/8, 127.0.0.1");
        let remote = IpAddr::from_str("198.51.100.20").unwrap();
        assert_eq!(
            resolve_client_ip(remote, Some("1.2.3.4"), &trusted),
            remote
        );
    }

    #[test]
    fn test_resolve_client_ip_strips_trusted_hops_from_right() {
        let trusted = parse_trusted_proxies("10.0.0.0/8, 172.16.0.0/12");
        let remote = IpAddr::from_str("10.0.0.5").unwrap();
        assert_eq!(
            resolve_client_ip(remote, Some("9.9.9.9, 1.2.3.4, 172.16.1.2"), &trusted),
            IpAddr::from_str("1.2.3.4").unwrap()
        );
        assert_eq!(
            resolve_client_ip(remote, Some("10.1.2.3, 172.16.1.2"), &trusted),
            remote
        );
    }

    #[test]
    fn test_resolve_client_ip_fail_closed_on_malformed_tail() {
        let trusted = parse_trusted_proxies("127.0.0.1");
        let remote = IpAddr::from_str("127.0.0.1").unwrap();
        assert_eq!(
            resolve_client_ip(remote, Some("1.2.3.4, not-an-ip"), &trusted),
            remote
        );
        assert_eq!(
            resolve_client_ip(remote, Some("1.2.3.4, "), &trusted),
            remote
        );
    }

    #[test]
    fn test_cidr_boundaries_and_ipv4_mapped_ipv6() {
        let v4_all = IpCidr::parse("0.0.0.0/0").unwrap();
        assert!(v4_all.contains(IpAddr::from_str("8.8.8.8").unwrap()));
        assert!(IpCidr::parse("10.0.0.0/33").is_none());
        assert!(IpCidr::parse("2001:db8::/129").is_none());

        let v4_24 = IpCidr::parse("192.168.1.0/24").unwrap();
        assert!(v4_24.contains(IpAddr::from_str("::ffff:192.168.1.42").unwrap()));
        assert!(!v4_24.contains(IpAddr::from_str("::ffff:192.168.2.42").unwrap()));

        let v6_64 = IpCidr::parse("2001:db8:abcd:0012::/64").unwrap();
        assert!(v6_64.contains(IpAddr::from_str("2001:db8:abcd:12::99").unwrap()));
        assert!(!v6_64.contains(IpAddr::from_str("2001:db8:abcd:13::1").unwrap()));

        let v6_all = IpCidr::parse("::/0").unwrap();
        assert!(v6_all.contains(IpAddr::from_str("fe80::1").unwrap()));
        assert!(!v6_all.contains(IpAddr::from_str("127.0.0.1").unwrap()));
    }
}
