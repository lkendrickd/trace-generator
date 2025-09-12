#!/usr/bin/env python3
"""
Simple Kafka Consumer for OTLP Traces
Consumes traces from the otlp_traces topic and logs them
"""

import logging
import os
import sys
from datetime import datetime
from kafka import KafkaConsumer

# Import OTLP protobuf modules for parsing
try:
    from opentelemetry.proto.trace.v1.trace_pb2 import TracesData
    from opentelemetry.proto.common.v1.common_pb2 import InstrumentationScope
    from opentelemetry.proto.resource.v1.resource_pb2 import Resource
    PROTOBUF_AVAILABLE = True
except ImportError:
    PROTOBUF_AVAILABLE = False
    logging.warning("OTLP protobuf modules not available, will log raw data only")

# Configure logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s',
    handlers=[
        logging.StreamHandler(sys.stdout)
    ]
)
logger = logging.getLogger('trace-consumer')

class TraceConsumer:
    def __init__(self):
        self.kafka_broker = os.getenv('KAFKA_BROKER', 'redpanda:9092')
        self.topic = os.getenv('KAFKA_TOPIC', 'otlp_traces')
        self.group_id = os.getenv('KAFKA_GROUP_ID', 'trace-consumer-group')
        self.consumer = None

    def create_consumer(self):
        """Create Kafka consumer with proper configuration"""
        try:
            self.consumer = KafkaConsumer(
                self.topic,
                bootstrap_servers=[self.kafka_broker],
                group_id=self.group_id,
                auto_offset_reset='earliest',
                enable_auto_commit=True,
                auto_commit_interval_ms=1000,
            )
            logger.info(f"Connected to Kafka broker: {self.kafka_broker}")
            logger.info(f"Consuming from topic: {self.topic}")
            logger.info(f"Consumer group: {self.group_id}")
        except Exception as e:
            logger.error(f"Failed to create consumer: {e}")
            raise

    def extract_trace_info(self, message_value):
        """Extract key information from binary trace data for logging"""
        try:
            if message_value is None:
                return "Empty message"

            # Try to parse OTLP protobuf data
            if PROTOBUF_AVAILABLE:
                try:
                    # Import TracesData inside the function to ensure it's always available
                    from opentelemetry.proto.trace.v1.trace_pb2 import TracesData
                    traces_data = TracesData()
                    traces_data.ParseFromString(message_value)
                    
                    trace_ids = []
                    service_names = []
                    
                    # Extract trace information from all resource spans
                    for resource_spans in traces_data.resource_spans:
                        # Get service name from resource attributes
                        service_name = "unknown-service"
                        if resource_spans.resource.attributes:
                            for attr in resource_spans.resource.attributes:
                                if attr.key == "service.name":
                                    service_name = attr.value.string_value
                                    break
                        
                        # Extract trace IDs from spans
                        for scope_spans in resource_spans.scope_spans:
                            for span in scope_spans.spans:
                                # Convert trace_id bytes to hex string
                                trace_id_hex = span.trace_id.hex()
                                if trace_id_hex not in trace_ids:
                                    trace_ids.append(trace_id_hex)
                                    service_names.append(service_name)
                    
                    if trace_ids:
                        # Return the first trace ID found
                        return f"Trace ID: {trace_ids[0]} (Service: {service_names[0]})"
                    else:
                        return f"OTLP data parsed but no traces found ({len(message_value)} bytes)"
                        
                except Exception as parse_error:
                    logger.debug(f"Failed to parse OTLP protobuf: {parse_error}")
                    # Fall back to basic size info
                    return f"OTLP trace data: {len(message_value)} bytes (parse failed)"
            else:
                # Fallback when protobuf modules not available
                return f"OTLP trace data: {len(message_value)} bytes"

        except Exception as e:
            return f"Error extracting trace info: {e}"

    def consume_traces(self):
        """Main consumption loop"""
        if not self.consumer:
            logger.error("Consumer not initialized")
            return

        logger.info("Starting trace consumption...")

        message_count = 0
        start_time = datetime.now()

        try:
            for message in self.consumer:
                message_count += 1

                # Log basic message info
                logger.info(f"Consumed message #{message_count}")
                logger.info(f"  Topic: {message.topic}")
                logger.info(f"  Partition: {message.partition}")
                logger.info(f"  Offset: {message.offset}")
                logger.info(f"  Timestamp: {datetime.fromtimestamp(message.timestamp / 1000)}")

                # Extract and log trace information
                trace_info = self.extract_trace_info(message.value)
                logger.info(f"  Trace Info: {trace_info}")

                # Log processing stats every 10 messages
                if message_count % 10 == 0:
                    elapsed = datetime.now() - start_time
                    rate = message_count / elapsed.total_seconds()
                    logger.info(f"Processing stats: {message_count} messages, {rate:.2f} msg/sec")

        except KeyboardInterrupt:
            logger.info("Consumer stopped by user")
        except Exception as e:
            logger.error(f"Error in consumption loop: {e}")
        finally:
            if self.consumer:
                self.consumer.close()
                logger.info("Consumer closed")

            # Final stats
            end_time = datetime.now()
            total_time = end_time - start_time
            if total_time.total_seconds() > 0:
                final_rate = message_count / total_time.total_seconds()
                logger.info(f"Final stats: {message_count} messages processed in {total_time}, rate: {final_rate:.2f} msg/sec")

def main():
    logger.info("Starting Kafka Trace Consumer")

    consumer = TraceConsumer()

    try:
        consumer.create_consumer()
        consumer.consume_traces()
    except Exception as e:
        logger.error(f"Failed to start consumer: {e}")
        sys.exit(1)

if __name__ == "__main__":
    main()
