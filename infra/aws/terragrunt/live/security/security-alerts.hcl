# The rare events worth an email, read by security-events (which sends it) and forward-events
# (which brings them from other regions). Routine role, policy and security group edits aren't
# here: every apply makes them, and CloudTrail keeps them.
locals {
  detail_types = ["AWS API Call via CloudTrail", "AWS Console Sign In via CloudTrail"]

  alerts = {
    for name, alert in local.rare_events : name => {
      title = alert.title
      # EventBridge rejects an "$or" of one.
      pattern = (length(alert.match) == 1
        ? jsonencode({ detail-type = local.detail_types, detail = alert.match[0] })
        : jsonencode({ detail-type = local.detail_types, detail = { "$or" = alert.match } })
      )
    }
  }

  # What other regions send here: every change to the services watched below, and anything root
  # does. Broader than the alerts, which do the exact filtering, so there's one rule per region.
  forwarded = jsonencode({
    detail-type = local.detail_types
    detail = { "$or" = concat(
      local.rare_events.root-activity.match,
      [{ eventSource = distinct(flatten([for alert in local.rare_events : [for m in alert.match : try(m.eventSource, [])]])) }],
    ) }
  })

  rare_events = {
    root-activity = {
      title = "The root user did something"
      match = [{ userIdentity = { type = ["Root"], invokedBy = [{ exists = false }] } }]
    }

    new-sign-in-route = {
      title = "Someone gained a new way to sign in to AWS"
      match = [
        {
          eventSource = ["iam.amazonaws.com"]
          eventName = [
            "CreateUser", "CreateAccessKey", "CreateLoginProfile", "UpdateLoginProfile",
            "CreateOpenIDConnectProvider", "UpdateOpenIDConnectProviderThumbprint",
            "AddClientIDToOpenIDConnectProvider", "CreateSAMLProvider", "UpdateSAMLProvider",
          ]
        },
        # Identity Center: its users, groups, and what they may do.
        {
          eventSource = ["sso.amazonaws.com", "sso-directory.amazonaws.com", "identitystore.amazonaws.com"]
          eventName = [
            "CreateUser", "CreateGroupMembership", "AddMemberToGroup", "UpdatePassword",
            "CreateAccountAssignment", "CreatePermissionSet", "PutInlinePolicyToPermissionSet",
            "AttachManagedPolicyToPermissionSet",
            "AttachCustomerManagedPolicyReferenceToPermissionSet",
          ]
        },
      ]
    }

    more-access = {
      title = "An identity was given more access"
      match = [
        {
          eventSource = ["iam.amazonaws.com"]
          eventName = [
            "UpdateAssumeRolePolicy", "DeleteRolePermissionsBoundary", "DeleteUserPermissionsBoundary",
            "AttachUserPolicy", "PutUserPolicy", "AddUserToGroup", "AttachGroupPolicy", "PutGroupPolicy",
          ]
        },
        {
          eventSource       = ["iam.amazonaws.com"]
          eventName         = ["AttachRolePolicy"]
          requestParameters = { policyArn = [for name in ["AdministratorAccess", "IAMFullAccess", "PowerUserAccess"] : "arn:aws:iam::aws:policy/${name}"] }
        },
      ]
    }

    monitoring-disabled = {
      title = "Logging, alerts or a guardrail was turned off or changed"
      match = [
        { eventSource = ["cloudtrail.amazonaws.com"], eventName = ["StopLogging", "DeleteTrail", "UpdateTrail", "PutEventSelectors"] },
        { eventSource = ["guardduty.amazonaws.com"], eventName = ["DeleteDetector", "UpdateDetector", "CreateFilter", "UpdateFilter", "CreateIPSet", "CreateTrustedEntitySet"] },
        { eventSource = ["events.amazonaws.com"], eventName = ["DeleteRule", "DisableRule", "RemoveTargets"] },
        { eventSource = ["sns.amazonaws.com"], eventName = ["Unsubscribe", "DeleteTopic"] },
        { eventSource = ["s3.amazonaws.com"], eventName = ["PutAccountPublicAccessBlock", "DeleteAccountPublicAccessBlock"] },
      ]
    }
  }
}
