import json
import os
import boto3
from botocore.exceptions import ClientError

sns = boto3.client("sns")

SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
STOP_INSTANCES = os.environ.get("STOP_INSTANCES", "true").lower() == "true"


def _extract_instance_id(event: dict) -> str | None:
    """
    GuardDuty finding payload typically includes:
    detail.resource.instanceDetails.instanceId
    """
    try:
        return (
            event["detail"]["resource"]["instanceDetails"]["instanceId"]
        )
    except Exception:
        return None


def _stop(ec2, instance_id: str) -> str:
    """
    Stops the instance, which keeps its disk to look into. EC2 won't stop most spot instances
    (Karpenter's nodes, for one), so those are terminated.
    """
    try:
        ec2.stop_instances(InstanceIds=[instance_id])
        return "stopped"
    except ClientError as e:
        if e.response["Error"]["Code"] != "UnsupportedOperation":
            raise

    reservations = ec2.describe_instances(InstanceIds=[instance_id])["Reservations"]
    if reservations[0]["Instances"][0].get("InstanceLifecycle") != "spot":
        raise RuntimeError("EC2 can't stop it, and it isn't a spot instance")
    ec2.terminate_instances(InstanceIds=[instance_id])
    return "terminated"


def _publish(subject: str, message: str) -> None:
    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=subject[:100],  # SNS subject limit protection
        Message=message,
    )


def handler(event, context):
    finding_id = event.get("detail", {}).get("id", "unknown")
    finding_type = event.get("detail", {}).get("type", "unknown")
    region = event.get("region", "unknown")
    account = event.get("account", "unknown")
    severity = event.get("detail", {}).get("severity", "unknown")

    instance_id = _extract_instance_id(event)
    if not instance_id:
        _publish(
            subject="GuardDuty crypto auto-kill: unable to extract instance",
            message=json.dumps(event, indent=2)[:20000],
        )
        return {"ok": False, "reason": "no_instance_id"}

    outcome = "left running (stopping is off)"
    error = None

    if STOP_INSTANCES:
        try:
            # The finding's region, which may not be this function's.
            outcome = _stop(boto3.client("ec2", region_name=event["region"]), instance_id)
        except Exception as e:
            outcome = "STILL RUNNING, stopping it failed"
            error = repr(e)

    msg = {
        "summary": "GuardDuty cryptomining response",
        "account": account,
        "region": region,
        "finding_id": finding_id,
        "finding_type": finding_type,
        "severity": severity,
        "instance_id": instance_id,
        "outcome": outcome,
        "error": error,
    }

    _publish(
        subject=f"Cryptomining on {instance_id}: {outcome}",
        message=json.dumps(msg, indent=2)[:20000],
    )

    return {"ok": error is None, **msg}
