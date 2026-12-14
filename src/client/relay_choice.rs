pub(crate) fn saved_node<'a>(
    selected: &'a str,
    mut nodes: impl Iterator<Item = &'a str>,
) -> Option<&'a str> {
    (!selected.is_empty() && nodes.any(|node| node == selected)).then_some(selected)
}

// A controller may suggest a saved node only when it is initiating the relay.
// Peer-initiated RelayResponse messages already have a live endpoint and UUID.
pub(crate) fn attempt<'a>(
    offered: &'a str,
    preferred: Option<&'a str>,
    number: usize,
    normal_timeout_ms: u64,
) -> (&'a str, u64) {
    if number == 1 {
        if let Some(node) = preferred {
            if !node.is_empty() && !node.eq_ignore_ascii_case(offered) {
                return (node, normal_timeout_ms.min(2500));
            }
        }
    }
    (offered, normal_timeout_ms)
}

#[cfg(test)]
mod tests {
    use super::{attempt, saved_node};

    #[test]
    fn only_select_a_saved_node_for_this_peer() {
        let nodes = ["east", "west"];
        for (selected, result) in [
            ("east", Some("east")),
            ("west", Some("west")),
            ("", None),
            ("removed", None),
        ] {
            assert_eq!(saved_node(selected, nodes.into_iter()), result);
        }
    }

    #[test]
    fn auto_and_matching_relay_keep_the_original_timeout() {
        for node in [None, Some(""), Some("EAST")] {
            for i in 1..=3 {
                assert_eq!(attempt("east", node, i, 18000), ("east", 18000));
            }
        }
    }

    #[test]
    fn prefer_a_saved_node_once_then_use_the_offer() {
        assert_eq!(attempt("east", Some("west"), 1, 18000), ("west", 2500));
        for i in 2..=3 {
            assert_eq!(attempt("east", Some("west"), i, 18000), ("east", 18000));
        }
    }
}
