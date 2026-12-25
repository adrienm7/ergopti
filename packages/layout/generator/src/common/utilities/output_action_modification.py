import re

from utilities.logger import logger

LOGS_INDENTATION = "\t"


def convert_actions_to_outputs(body: str) -> str:
    """Convert all action="..." attributes to output="..."."""
    logger.info(
        "%s🔹 Converting all action attributes to output…",
        LOGS_INDENTATION + "\t",
    )
    return re.sub(r'action="([^"]+)"', r'output="\1"', body)


def ensure_action_block_exists(body: str, action_id: str) -> str:
    """
    Ensure an <action id="..."> block exists.
    - Matches <action ... id="ID" ...> or <action ... id='ID' ...> wherever the id attribute is placed.
    - If missing, inserts the block before the closing </actions>, using the same indentation.
    """
    logger.debug(
        '%sEnsuring <action id="%s"> block exists…',
        LOGS_INDENTATION + "\t",
        action_id,
    )

    # Match <action ... id="action_id" ...> or with single quotes, id can be anywhere in the tag
    pattern = rf'<action\b[^>]*\bid\s*=\s*(["\']){re.escape(action_id)}\1'

    if not re.search(pattern, body):
        indentation = "\n\t\t"
        block = (
            f'{indentation}<action id="{action_id}">{indentation}'
            f'\t<when state="none" output="{action_id}"/>{indentation}'
            f"</action>"
        )

        # Insert the <action> block just before the end of the <actions> block
        body = re.sub(r"(\s*</actions>)", block + r"\1", body, count=1)

    return body
