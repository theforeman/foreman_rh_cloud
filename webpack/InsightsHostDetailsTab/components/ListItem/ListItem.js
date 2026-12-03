import React, { useState } from 'react';
import {
  AccordionContent,
  AccordionItem,
  AccordionToggle,
  Flex,
  FlexItem,
  Truncate,
} from '@patternfly/react-core';
import { ExternalLinkAltIcon } from '@patternfly/react-icons';
import PropTypes from 'prop-types';
import { translate as __ } from 'foremanReact/common/I18n';
import InsightsLabel from '../../../InsightsCloudSync/Components/InsightsTable/InsightsLabel';

const ListItem = ({ id, title, totalRisk, resultsUrl, solutionUrl }) => {
  const [isExpanded, setIsExpanded] = useState(false);
  const toggleId = `insights-hit-${id}-toggle`;

  const knowledgebaseLink = solutionUrl && (
    <p>
      <a href={solutionUrl} target="_blank" rel="noopener noreferrer">
        {__('Knowledgebase article')} <ExternalLinkAltIcon />
      </a>
    </p>
  );

  const insightsCloudLink = resultsUrl && (
    <p>
      <a href={resultsUrl} target="_blank" rel="noopener noreferrer">
        {__('Read more about it in RH cloud insights')}
        <ExternalLinkAltIcon />
      </a>
    </p>
  );

  return (
    <AccordionItem isExpanded={isExpanded}>
      <AccordionToggle
        id={toggleId}
        onClick={() => setIsExpanded(currentValue => !currentValue)}
      >
        <Flex
          alignItems={{ default: 'alignItemsCenter' }}
          justifyContent={{ default: 'justifyContentSpaceBetween' }}
          flexWrap={{ default: 'nowrap' }}
        >
          <FlexItem>
            <Truncate content={title} />
          </FlexItem>
          <FlexItem>
            <InsightsLabel value={totalRisk} />
          </FlexItem>
        </Flex>
      </AccordionToggle>
      <AccordionContent aria-labelledby={toggleId}>
        {isExpanded && (
          <>
            <p>{title}</p>
            {knowledgebaseLink}
            {insightsCloudLink}
          </>
        )}
      </AccordionContent>
    </AccordionItem>
  );
};

ListItem.propTypes = {
  id: PropTypes.oneOfType([PropTypes.number, PropTypes.string]),
  title: PropTypes.string.isRequired,
  totalRisk: PropTypes.number.isRequired,
  resultsUrl: PropTypes.string,
  solutionUrl: PropTypes.string,
};

ListItem.defaultProps = {
  id: 'recommendation',
  resultsUrl: '',
  solutionUrl: '',
};

export default ListItem;
