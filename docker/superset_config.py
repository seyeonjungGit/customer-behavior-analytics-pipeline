# superset_config.py
import os

FEATURE_FLAGS = {
    "DASHBOARD_CROSS_FILTERS": True,
    "DASHBOARD_NATIVE_FILTERS": True,
}

SECRET_KEY = os.environ["SUPERSET_SECRET_KEY"]
