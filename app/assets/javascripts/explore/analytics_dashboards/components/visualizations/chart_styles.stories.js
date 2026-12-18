import { computed } from 'vue';
import { GlLineChart, GlStackedColumnChart } from '@gitlab/ui/src/charts';
import FormattedTooltipContent from '~/glql/components/presenters/chart/formatted_tooltip_content.vue';
import BarListChart from './bar_list_chart.vue';
import DivergingBarChart from './diverging_bar_chart.vue';
import HeatMapChart from './heat_map_chart.vue';
import { CHART_STYLER_INJECTION_KEY, CHART_STYLES, createStyler } from './chart_styles';
import { formatTooltipValue, tooltipRows } from './styled_chart_tooltip';

export default {
  title: 'explore/analytics_dashboards/components/visualizations/chart_styles',
  argTypes: {
    chartStyle: {
      control: { type: 'select' },
      options: CHART_STYLES,
      description: 'The style the dashboard provides. Every chart below follows it.',
    },
  },
};

const days = ['Nov 3', 'Nov 4', 'Nov 5', 'Nov 6', 'Nov 7', 'Nov 8', 'Nov 9'];

const sessions = [
  { name: 'Chat', data: [420, 510, 480, 560, 610, 300, 280] },
  { name: 'Code review', data: [120, 160, 150, 190, 210, 90, 70] },
  { name: 'Fix pipeline', data: [60, 80, 70, 110, 95, 40, 30] },
];

const outcomes = [
  { name: 'Approved', data: [32, 41, 38, 45, 52, 47, 55] },
  { name: 'Changes requested', data: [18, 22, 19, 24, 21, 26, 23] },
  { name: 'Abandoned', data: [6, 8, 5, 9, 7, 6, 8] },
];

const creditsWent = [
  { name: 'Chat', value: 85600, share: 89 },
  { name: 'Software Dev', value: 4600, share: 5 },
  { name: 'Developer', value: 2200, share: 2 },
  { name: 'Code Suggestions', value: 833, share: 0.9 },
];

const creditsByModel = [
  ['Claude Sonnet', 41000, 9000, 3000],
  ['GPT-5', 18000, 6000, 1500],
  ['Codestral', 4000, 2500, 900],
].map(([name, chat, review, fix]) => ({
  name,
  segments: [
    { name: 'Chat', value: chat },
    { name: 'Code review', value: review },
    { name: 'Fix pipeline', value: fix },
  ],
}));

const usersVsSessions = [
  { name: 'Power (100+)', values: [107, 3467] },
  { name: 'Heavy (25–99)', values: [288, 2111] },
  { name: 'Regular (5–24)', values: [472, 902] },
  { name: 'Light (1–4)', values: [531, 172] },
];

const tiers = ['Power', 'Heavy', 'Regular', 'Light'];
const capabilities = ['Chat', 'Code review', 'Fix pipeline', 'Code suggestions', 'Security'];
const heatCells = tiers.flatMap((row, r) =>
  capabilities.map((column, c) => ({ row, column, value: Math.round(900 / (r + 1) / (c + 1)) })),
);

const panel = (title, body) => `
  <section class="gl-border gl-flex gl-min-w-0 gl-flex-col gl-gap-3 gl-rounded-lg gl-border-default gl-bg-default gl-p-5">
    <h3 class="gl-heading-5 gl-m-0">${title}</h3>
    ${body}
  </section>`;

// The default tooltip takes a column's swatch from its border, which is the surface color in the
// modern style, so the rows come from the styler.
const tooltipSlots = `
  <template #tooltip-title="{ params }">{{ params && params.value }}</template>
  <template #tooltip-content="{ params }">
    <formatted-tooltip-content :content="tooltipRows(params)" :format-value="formatRowValue" />
  </template>`;

const Template = (args, { argTypes }) => ({
  components: {
    BarListChart,
    DivergingBarChart,
    FormattedTooltipContent,
    GlLineChart,
    GlStackedColumnChart,
    HeatMapChart,
  },
  props: Object.keys(argTypes),
  // The same styler a dashboard would provide, so the control switches every chart at once.
  provide() {
    return { [CHART_STYLER_INJECTION_KEY]: computed(() => this.styler) };
  },
  data() {
    return {
      days,
      creditsWent,
      creditsByModel,
      usersVsSessions,
      heatCells,
      divergingNames: ['Share of users', 'Share of sessions'],
    };
  },
  computed: {
    styler() {
      return createStyler(this.chartStyle);
    },
    columnBars() {
      return this.styler.columnBars(sessions, { stacked: true });
    },
    palette() {
      return sessions.map((_, index) => this.styler.color(index));
    },
    columnOption() {
      return this.styler.chartOption('column');
    },
    lines() {
      return this.styler.lineSeries(
        outcomes.map(({ name, data }) => ({
          name,
          data: data.map((value, row) => [row, value]),
        })),
      );
    },
    lineOption() {
      const option = this.styler.chartOption('line');
      return {
        ...option,
        xAxis: { ...option.xAxis, type: 'category', data: days, name: '' },
        yAxis: { ...option.yAxis, name: '' },
      };
    },
  },
  methods: {
    tooltipRows(params) {
      return tooltipRows(params, this.styler);
    },
    formatRowValue(_seriesName, value) {
      return formatTooltipValue(value);
    },
  },
  template: `
    <div class="gl-flex gl-flex-col gl-gap-5 gl-bg-subtle gl-p-5" data-testid="chart-style-gallery">
      <h2 class="gl-heading-4 gl-m-0">Follow the style</h2>
      <div class="gl-grid gl-grid-cols-1 gl-gap-5 @md/panel:gl-grid-cols-2">
        ${panel('Bar list', '<bar-list-chart :data="creditsWent" color="blue" />')}
        ${panel('Stacked bar list', '<bar-list-chart :data="creditsByModel" />')}
        ${panel(
          'Diverging bars',
          '<diverging-bar-chart :data="usersVsSessions" :series-names="divergingNames" />',
        )}
        ${panel('Heat map', '<heat-map-chart :data="heatCells" />')}
        ${panel(
          'Stacked columns',
          `<gl-stacked-column-chart
            :bars="columnBars"
            :group-by="days"
            :option="columnOption"
            presentation="stacked"
            :custom-palette="palette"
            :include-legend-avg-max="false"
            x-axis-type="category"
            x-axis-title=""
            y-axis-title=""
            :height="240"
            responsive
          >${tooltipSlots}</gl-stacked-column-chart>`,
        )}
        ${panel(
          'Lines',
          `<gl-line-chart
            :data="lines"
            :option="lineOption"
            :include-legend-avg-max="false"
            :height="240"
            responsive
          >${tooltipSlots}</gl-line-chart>`,
        )}
      </div>
    </div>`,
});

export const Classic = Template.bind({});
Classic.args = { chartStyle: 'classic' };

export const Modern = Template.bind({});
Modern.args = { chartStyle: 'modern' };

export const Patterned = Template.bind({});
Patterned.args = { chartStyle: 'patterned' };
