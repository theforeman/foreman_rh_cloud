import React, { useEffect, useState, useMemo } from 'react';
import PropTypes from 'prop-types';
import { useDispatch } from 'react-redux';
import { push } from 'connected-react-router';
import { useHistory } from 'react-router-dom';
import { Bullseye, DropdownItem, Title } from '@patternfly/react-core';
import {
  ChartDonut,
  ChartLegend,
  ChartLabel,
  ChartTooltip,
} from '@patternfly/react-charts/victory';
import { STATUS } from 'foremanReact/constants';
import { useAPI } from 'foremanReact/common/hooks/API/APIHooks';
import CardTemplate from 'foremanReact/components/HostDetails/Templates/CardItem/CardTemplate';
import { translate as __ } from 'foremanReact/common/I18n';
import SkeletonLoader from 'foremanReact/components/common/SkeletonLoader';
import { insightsCloudUrl } from '../InsightsCloudSync/InsightsCloudSyncHelpers';
import { getInitialRisks, theme } from './InsightsTabConstants';

const InsightsTotalRiskCard = ({ hostDetails }) => {
  const { id, insights_attributes: insightsFacet } = hostDetails;
  const uuid = insightsFacet?.uuid;
  // eslint-disable-next-line camelcase
  const isIop = insightsFacet?.use_iop_mode;
  const [totalRisks, setTotalRisks] = useState(getInitialRisks());
  const hashHistory = useHistory();
  const dispatch = useDispatch();
  const API_KEY = `HOST_${id}_RECOMMENDATIONS`;
  const API_OPTIONS = useMemo(() => ({ key: API_KEY }), [API_KEY]);

  // This will keep the API call from being triggered if there's no host id.
  const url = isIop
    ? uuid && insightsCloudUrl(`api/insights/v1/system/${uuid}`)
    : id && insightsCloudUrl(`hits/${id}`);
  const { status = STATUS.PENDING, response } = useAPI('get', url, API_OPTIONS);

  const checkRisks = useMemo(() => {
    if (!response || status !== STATUS.RESOLVED) {
      return getInitialRisks();
    }

    const risks = getInitialRisks();
    if (isIop) {
      const {
        low_hits: lowHits = 0,
        moderate_hits: moderateHits = 0,
        important_hits: importantHits = 0,
        critical_hits: criticalHits = 0,
        hits = 0,
      } = response;

      risks[1].value += lowHits;
      risks[2].value += moderateHits;
      risks[3].value += importantHits;
      risks[4].value += criticalHits;
      risks.total = hits;
    } else {
      const { hits = [] } = response;
      hits.forEach(({ total_risk: risk }) => {
        risks[risk].value += 1;
      });
      risks.total = hits.length;
    }
    return risks;
  }, [response, status, isIop]);

  useEffect(() => {
    setTotalRisks(checkRisks);
  }, [checkRisks]);

  if (!insightsFacet) return null;

  const onChartClick = (evt, { index }) => {
    hashHistory.push(`/Insights`);
    !isIop &&
      dispatch(
        push({
          search: `search=total_risk+%3D+${index + 1}`,
        })
      );
  };

  const onChartHover = (evt, { index }) => [
    {
      mutation: ({ style }) => ({
        style: { ...style, fill: totalRisks[index + 1]?.hoverFill },
      }),
    },
  ];

  const { 1: low, 2: moderate, 3: important, 4: critical, total } = totalRisks;

  // eslint-disable-next-line react/prop-types
  const LegendLabel = ({ index, ...rest }) => {
    if (isIop) {
      return <ChartLabel {...rest} />;
    }
    return (
      <a key={index} onClick={() => onChartClick(null, { index })}>
        <ChartLabel {...rest} />
      </a>
    );
  };

  const legend = (
    <ChartLegend
      height={400}
      width={200}
      fontSize={14}
      rowGutter={{ top: -5, bottom: -5 }}
      orientation="vertical"
      labelComponent={<LegendLabel />}
      data={[
        { name: `${low.title}: ${low.value}` },
        { name: `${moderate.title}: ${moderate.value}` },
        { name: `${important.title}: ${important.value}` },
        { name: `${critical.title}: ${critical.value}` },
      ]}
    />
  );

  const cardBody = (
    <ChartDonut
      ariaDesc="Number of recommendations total-risks"
      constrainToVisibleArea
      data={[
        { x: low.title, y: low.value },
        { x: moderate.title, y: moderate.value },
        { x: important.title, y: important.value },
        { x: critical.title, y: critical.value },
      ]}
      labels={({ datum: { x, y } }) => `${x}: ${y}`}
      labelComponent={
        <ChartTooltip constrainToVisibleArea renderInPortal={false} />
      }
      legendComponent={legend}
      legendPosition="right"
      subTitle="Recommendations"
      title={`${total}`}
      padding={{
        bottom: 20,
        left: 20,
        right: 140,
        top: 20,
      }}
      width={350}
      theme={theme}
      events={[
        {
          target: 'data',
          eventHandlers: {
            onClick: onChartClick,
            onMouseOver: onChartHover,
            onMouseOut: () => [{ mutation: () => null }],
          },
        },
      ]}
    />
  );

  return (
    <CardTemplate
      header={__('Total risks')}
      overrideDropdownProps={{ id: 'total-risks-dropdown-container' }}
      dropdownItems={[
        <DropdownItem
          key="insights-tab"
          ouiaId="insights-tab-dropdown-item"
          onClick={() => hashHistory.push(`/Insights`)}
        >
          {__('View all recommendations')}
        </DropdownItem>,
      ]}
    >
      <SkeletonLoader
        status={status}
        emptyState={
          <Bullseye>
            <Title ouiaId="no-results-title" headingLevel="h4">
              {__('No results found')}
            </Title>
          </Bullseye>
        }
      >
        <div id="rh-cloud-total-risk-card">{cardBody}</div>
      </SkeletonLoader>
    </CardTemplate>
  );
};

InsightsTotalRiskCard.propTypes = {
  hostDetails: PropTypes.object.isRequired,
};

export default InsightsTotalRiskCard;
