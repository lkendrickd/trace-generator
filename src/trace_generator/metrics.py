# metrics.py
"""Manages Prometheus metrics for the trace generator."""

import logging
from typing import Dict, List
from prometheus_client import Counter, Gauge, Histogram, REGISTRY

logger = logging.getLogger(__name__)


class MetricsManager:
    """Manages the lifecycle of Prometheus metrics based on scenario definitions."""

    def __init__(self, metrics_definitions: List[Dict]):
        self.metrics: Dict[str, any] = {}
        self._initialize_metrics(metrics_definitions)

    def _initialize_metrics(self, metrics_definitions: List[Dict]):
        """Initializes Prometheus metrics from the provided definitions."""
        for metric_def in metrics_definitions:
            name = metric_def.get("name")
            description = metric_def.get("description", "")
            labels = metric_def.get("labels", [])
            metric_type = metric_def.get("type")

            if name in self.metrics:
                logger.warning(f"Metric '{name}' is already defined. Skipping.")
                continue

            try:
                metric = self._create_metric(name, description, labels, metric_type)
                self.metrics[name] = metric
                logger.info(f"Initialized metric '{name}' of type '{metric_type}'")
            except ValueError as e:
                logger.error(f"Failed to create metric '{name}': {e}")


    def _create_metric(self, name: str, description: str, labels: List[str], metric_type: str):
        """Creates a Prometheus metric object based on its type."""
        if metric_type == "counter":
            return Counter(name, description, labels)
        if metric_type == "gauge":
            return Gauge(name, description, labels)
        if metric_type == "histogram":
            return Histogram(name, description, labels)
        raise ValueError(f"Unknown metric type: {metric_type}")

    def update_metric(self, name: str, value: float, labels: Dict[str, str]):
        """Updates a metric with a new value."""
        if name not in self.metrics:
            logger.warning(f"Metric '{name}' not found. Cannot update.")
            return

        metric = self.metrics[name]

        # Filter labels to only include those defined for the metric
        valid_labels = {k: v for k, v in labels.items() if k in metric._labelnames}

        try:
            if isinstance(metric, Counter):
                metric.labels(**valid_labels).inc(value)
            elif isinstance(metric, Gauge):
                if "action" in labels and labels["action"] == "dec":
                    metric.labels(**valid_labels).dec(value)
                else:
                    metric.labels(**valid_labels).inc(value)
            elif isinstance(metric, Histogram):
                metric.labels(**valid_labels).observe(value)
        except Exception as e:
            logger.error(f"Error updating metric '{name}' with labels {valid_labels}: {e}")